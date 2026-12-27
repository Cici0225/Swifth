import Foundation

// 批次10 Core 迁入：发布相关已剔除（publishNew 新发帖、publish 回复/引用），
// 点赞、转发（CreateRetweet）、关注保留。

/// An immutable reference allows nested quotes without discarding the post needed by detail pages.
final class XQuote: Sendable {
    let post: XPost
    init(_ post: XPost) { self.post = post }
}

/// batch47（反馈2）：X 长文 Article 解析结果。
struct XArticleBlockData: Sendable, Hashable {
    var text: String? = nil
    var imageURL: String? = nil
    var imageWidth: Int? = nil
    var imageHeight: Int? = nil
}

struct XArticleData: Sendable, Hashable {
    var articleID: String? = nil
    var title: String? = nil
    var summary: String? = nil
    var coverURL: String? = nil
    var coverWidth: Int? = nil
    var coverHeight: Int? = nil
    var url: String? = nil
    var blocks: [XArticleBlockData] = []
    /// batch49（反馈1）：全文是否完整。plain_text
    /// 到达或 blocks 明显长于预览摘要才算完整；
    /// 只有截断预览时详情再拉全文，不拿预览冒充。
    var fullTextComplete = false
    var textLength: Int {
        blocks.compactMap(\.text).reduce(0) { $0 + $1.count }
    }
}

struct XPost: Sendable, Identifiable {
    var id: String
    let author: String
    let handle: String
    let avatar: String?
    let text: String
    var createdAt: Date?
    let pictures: [PicInfo]
    let videoCover: String?
    let videoURL: String?
    let quote: XQuote?
    var repostedBy: String? = nil
    var repostedByID: String? = nil
    var promoted: Bool = false
    let originalID: String
    var metrics = XMetrics()
    var replyTo: String? = nil
    var attachments: [MixedMedia] = []
    var replyToHandles: [String] = []
    var authorID: String? = nil
    var pinned = false
    var profileUser: XProfileUser { XProfileUser(id: authorID, handle: handle, name: author, avatar: avatar) }
    var sensitive = false
    /// batch33（反馈6）：entities.hashtags 权威标签
    /// （含 # 前缀），此前只靠正文正则猜，日文假名等
    /// 非中英标签全漏，X 页看不到标签。
    var hashtags: [String] = []
    /// batch42（反馈9）：Space 卡（card audiospace 或
    /// entities /i/spaces/ 链接），此前整卡未解析、
    /// 信息流只剩链接文本无播放入口。
    var spaceID: String? = nil
    var spaceTitle: String? = nil
    var spaceState: String? = nil
    /// batch47（反馈2）：X 文章卡，此前整卡未解析。
    var article: XArticleData? = nil
    var media: [MixedMedia] {
        if !attachments.isEmpty { return attachments }
        return pictures.map(MixedMedia.pic)
            + (videoCover != nil || videoURL != nil
                ? [.video(VideoInfo(coverURL: videoCover, streamURLs: videoURL.map { [$0] } ?? []))] : [])
    }
    var url: URL { URL(string: "https://x.com/\(handle)/status/\(originalID)")! }
}

struct XMetrics: Sendable, Equatable {
    var likes = 0
    var reposts = 0
    var replies = 0
    var liked = false
    var reposted = false
}

struct XConversation: Sendable {
    let post: XPost?
    let replies: Paged<XPost>
    var ancestors: [XPost] = []
}

func parseXConversation(_ json: JSON, focalID: String, previousCursor: String? = nil) throws
    -> XConversation
{
    guard
        let instructions = json["data"]?["threaded_conversation_with_injections_v2"]?[
            "instructions"]?
            .array
    else { throw WeiboCoreError.api("X 暂时无法读取这条帖子的评论") }
    let page = parseXEntries(instructions, previousCursor: previousCursor)
    let posts = Dictionary(page.items.map { ($0.originalID, $0) }, uniquingKeysWith: { first, _ in first })
    let focal = posts[focalID]
    var ancestors: [XPost] = []
    var visited: Set<String> = [focalID]
    var parent = focal?.replyTo
    while let id = parent, visited.insert(id).inserted, let post = posts[id] {
        ancestors.append(post)
        parent = post.replyTo
    }
    var related: Set<String> = [focalID]
    for _ in page.items {
        for post in page.items
        where !visited.contains(post.originalID) && post.replyTo.map(related.contains) == true {
            related.insert(post.originalID)
        }
    }
    return XConversation(
        post: focal,
        replies: Paged(
            items: page.items.filter {
                $0.originalID != focalID && related.contains($0.originalID)
            }, nextCursor: page.nextCursor), ancestors: Array(ancestors.reversed()))
}

/// entities.hashtags[].text -> ["#tag", ...] 去重保序。
func parseXHashtags(_ entities: JSON?) -> [String] {
    var seen: Set<String> = []
    // batch34（反馈2）：entities 形状多路兜底——hashtags
    // 条目键名 text/tag/name 都有见过，cashtags 同收；
    // 只认 text 时整帖标签丢光且无日志可查。
    let items = (entities?["hashtags"]?.objects ?? [])
        + (entities?["cashtags"]?.objects ?? [])
    return items.compactMap { item in
        guard let text = item["text"]?.string
                ?? item["tag"]?.string
                ?? item["name"]?.string,
              !text.isEmpty else { return nil }
        let tag = text.hasPrefix("#") ? text : "#\(text)"
        return seen.insert(tag.lowercased()).inserted ? tag : nil
    }
}

/// batch34：note entity_set 与 legacy entities 两路合并
/// （此前 note 存在就只读 note，legacy 标签被丢）。
func parseXHashtags(note: JSON?, legacy: JSON) -> [String] {
    var seen: Set<String> = []
    return (parseXHashtags(note?["entity_set"])
        + parseXHashtags(legacy["entities"])).filter {
        seen.insert($0.lowercased()).inserted
    }
}

/// batch42（反馈9）：Space 卡多路解析——card.legacy
/// binding_values（audiospace 卡，key/value.string_value）
/// 与 entities.urls expanded_url 的 /i/spaces/<id>
/// 互为兜底；标题取 binding title，状态取 state。
func parseXSpace(root: JSON, legacy: JSON)
    -> (id: String?, title: String?, state: String?)
{
    var bindings: [String: String] = [:]
    let card = root["card"]?["legacy"] ?? legacy["card"]
    for item in card?["binding_values"]?.objects ?? [] {
        if let key = item["key"]?.string,
           let value = item["value"]?["string_value"]?.string
               ?? item["value"]?["string"]?.string {
            bindings[key] = value
        }
    }
    func spaceID(from text: String?) -> String? {
        guard let text,
              let range = text.range(
                of: #"/i/spaces/([A-Za-z0-9]{8,20})"#,
                options: .regularExpression)
        else { return nil }
        return String(text[range].split(separator: "/").last ?? "")
    }
    var id = spaceID(from: card?["url"]?.string)
        ?? bindings["audiospace_id"]
        ?? bindings["space_id"]
        ?? bindings["id"].flatMap { value in
            value.range(of: "^[A-Za-z0-9]{8,20}$",
                        options: .regularExpression) != nil
                && (card?["name"]?.string?
                    .contains("audiospace") == true)
                ? value : nil
        }
    if id == nil {
        for entity in legacy["entities"]?["urls"]?.objects ?? [] {
            if let found = spaceID(from: entity["expanded_url"]?.string)
                ?? spaceID(from: entity["url"]?.string) {
                id = found
                break
            }
        }
    }
    guard let id, !id.isEmpty else { return (nil, nil, nil) }
    return (id,
            bindings["title"] ?? bindings["audiospace_title"],
            bindings["state"] ?? bindings["audiospace_state"])
}

/// batch47（反馈2）+batch49（反馈1）：X 长文
/// Article 多路解析——GraphQL article.article_results
/// .result 为主，card/链接兜底。batch49 补读
/// plain_text/plainText/full_text 全文字段（此前
/// 只读 preview_text 预览+部分 blocks，送译原文
/// 本身截断，译文停在半句话），兼容 content_state
/// 下划线字段 entity_map/entity_ranges/
/// inline_style_ranges/media_items 与 entity 数组
/// {key,value} 形状；plain_text 与 blocks 取更
/// 完整者建正文块。拿不到全文只回标题摘要封面
/// 链接并标 fullTextComplete=false，详情再拉。
func parseXArticle(root: JSON, legacy: JSON) -> XArticleData? {
    let candidates: [JSON?] = [
        root["article"]?["article_results"]?["result"],
        root["article"]?["result"],
        root["article"],
        legacy["article"]?["article_results"]?["result"],
        legacy["article"],
    ]
    let article = candidates.compactMap { $0 }.first {
        $0["title"]?.string != nil
            || $0["preview_text"]?.string != nil
            || $0["plain_text"]?.string != nil
            || $0["plainText"]?.string != nil
            || $0["full_text"]?.string != nil
            || $0["content_state"] != nil
            || $0["cover_media"] != nil
    }
    // card 兜底（article 卡 binding_values）。
    var bindings: [String: String] = [:]
    var bindingImages: [String: String] = [:]
    let card = root["card"]?["legacy"] ?? legacy["card"]
    for item in card?["binding_values"]?.objects ?? [] {
        guard let key = item["key"]?.string else { continue }
        if let value = item["value"]?["string_value"]?.string
            ?? item["value"]?["string"]?.string {
            bindings[key] = value
        }
        if let image = item["value"]?["image_value"]?["url"]?.url
            ?? item["value"]?["image"]?["url"]?.url {
            bindingImages[key] = image
        }
    }
    let cardIsArticle = (card?["name"]?.string?
        .lowercased().contains("article") == true)
    func articleID(from text: String?) -> String? {
        guard let text,
              let range = text.range(
                of: #"/(?:i/)?article/([A-Za-z0-9]+)"#,
                options: .regularExpression)
        else { return nil }
        return String(text[range].split(separator: "/").last ?? "")
    }
    var id = article?["rest_id"]?.string
        ?? article?["id"]?.string
        ?? articleID(from: card?["url"]?.string)
        ?? bindings["article_id"]
    if id == nil {
        for entity in legacy["entities"]?["urls"]?.objects ?? [] {
            if let found = articleID(
                from: entity["expanded_url"]?.string)
                ?? articleID(from: entity["url"]?.string) {
                id = found
                break
            }
        }
    }
    guard article != nil || cardIsArticle || id != nil
    else { return nil }
    let title = article?["title"]?.string
        ?? (cardIsArticle ? bindings["title"] : nil)
    let summary = article?["preview_text"]?.string
        ?? article?["summary"]?.string
        ?? article?["description"]?.string
        ?? (cardIsArticle
            ? bindings["description"] ?? bindings["preview_text"]
            : nil)
    let coverInfo = article?["cover_media"]?["media_info"]
        ?? article?["cover_media"]
    let cover = coverInfo?["original_img_url"]?.url
        ?? coverInfo?["media_url_https"]?.url
        ?? article?["cover_media_url"]?.url
        ?? bindingImages["thumbnail_image_original"]
        ?? bindingImages["thumbnail_image"]
        ?? bindingImages["cover_image"]
    // 全文：content_state DraftJS blocks + entityMap
    // 图片实体；媒体 id→图 URL 递归收集兜底。
    var blocks: [XArticleBlockData] = []
    if let content = article?["content_state"]
        ?? article?["content"] {
        var mediaByID: [String: (String, Int?, Int?)] = [:]
        func collect(_ value: JSON?) {
            guard let value else { return }
            if let object = value.object {
                let info = object["media_info"] ?? value
                if let url = info["original_img_url"]?.url
                    ?? info["media_url_https"]?.url {
                    let key = object["media_id"]?.string
                        ?? object["id"]?.string
                        ?? object["media_key"]?.string
                    if let key {
                        mediaByID[key] = (
                            url,
                            info["original_img_width"]?.int
                                .map(Int.init(clamping:)),
                            info["original_img_height"]?.int
                                .map(Int.init(clamping:)))
                    }
                }
                for child in object.values { collect(child) }
            } else if let array = value.array {
                for child in array { collect(child) }
            }
        }
        collect(article)
        let entityMap = content["entityMap"]
            ?? content["entity_map"]
        func entity(_ key: JSON?) -> JSON? {
            guard let key else { return nil }
            if let map = entityMap?.object {
                if let k = key.string, let hit = map[k] {
                    return hit
                }
                if let i = key.int, let hit = map[String(i)] {
                    return hit
                }
            }
            if let array = entityMap?.array {
                // batch49：entity_map 数组形为
                // [{key:0,value:{...}}]，按 key 匹配
                // 并解 value；旧形直接下标。
                if let i = key.int,
                   let hit = array.first(where: {
                       $0["key"]?.int == i
                   }) {
                    return hit["value"] ?? hit
                }
                if let k = key.string,
                   let hit = array.first(where: {
                       $0["key"]?.string == k
                   }) {
                    return hit["value"] ?? hit
                }
                if let i = key.int, i >= 0, i < array.count {
                    let hit = array[Int(i)]
                    return hit["value"] ?? hit
                }
            }
            return nil
        }
        for block in content["blocks"]?.objects ?? [] {
            let text = block["text"]?.rawString?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            var image: (String, Int?, Int?)?
            for range in (block["entityRanges"]
                ?? block["entity_ranges"])?.objects ?? [] {
                guard let ent = entity(range["key"]) else {
                    continue
                }
                let data = ent["data"] ?? ent
                let items = data["mediaItems"]?.objects
                    ?? data["media_items"]?.objects ?? [data]
                for item in items {
                    let info = item["media_info"] ?? item
                    if let url = info["original_img_url"]?.url
                        ?? info["media_url_https"]?.url
                        ?? item["url"]?.url {
                        image = (
                            url,
                            info["original_img_width"]?.int
                                .map(Int.init(clamping:)),
                            info["original_img_height"]?.int
                                .map(Int.init(clamping:)))
                        break
                    }
                    let mediaID = item["mediaId"]?.string
                        ?? item["media_id"]?.string
                        ?? item["id"]?.string
                    if let mediaID, let hit = mediaByID[mediaID] {
                        image = hit
                        break
                    }
                }
                if image != nil { break }
            }
            if let image {
                blocks.append(XArticleBlockData(
                    imageURL: image.0,
                    imageWidth: image.1,
                    imageHeight: image.2))
            }
            if let text, !text.isEmpty, text != " " {
                blocks.append(XArticleBlockData(text: text))
            }
        }
    }
    // batch49（反馈1）：plain_text 全文与 blocks
    // 取更完整者。plain 更长时按段落建文字块，
    // blocks 里的图片块保留（详情置顶图抽取，
    // 位置不编造）；blocks 更完整时用 blocks。
    let plainText = article?["plain_text"]?.rawString
        ?? article?["plainText"]?.rawString
        ?? article?["full_text"]?.rawString
        ?? article?["fullText"]?.rawString
    let blocksTextLength = blocks.compactMap(\.text)
        .reduce(0) { $0 + $1.count }
    var fullTextComplete = false
    if let plainText,
       plainText.trimmingCharacters(
           in: .whitespacesAndNewlines).count
           > blocksTextLength {
        let paragraphs = plainText
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(
                in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !paragraphs.isEmpty {
            let images = blocks.filter {
                $0.imageURL != nil
            }
            blocks = paragraphs.map {
                XArticleBlockData(text: $0)
            } + images
            fullTextComplete = true
        }
    }
    if !fullTextComplete {
        // 无 plain_text 时：blocks 明显长于预览摘要
        // 才认完整；与摘要同长/更短多半是截断预览，
        // 标不完整让详情再拉全文。
        let summaryLength = summary?.count ?? 0
        fullTextComplete = blocksTextLength > 0
            && (summaryLength == 0
                || blocksTextLength > summaryLength * 3 / 2)
    }
    guard title != nil || summary != nil || id != nil
            || !blocks.isEmpty else { return nil }
    return XArticleData(
        articleID: id, title: title, summary: summary,
        coverURL: cover,
        coverWidth: coverInfo?["original_img_width"]?.int
            .map(Int.init(clamping:)),
        coverHeight: coverInfo?["original_img_height"]?.int
            .map(Int.init(clamping:)),
        url: id.map { "https://x.com/i/article/\($0)" }
            ?? card?["url"]?.url,
        blocks: blocks,
        fullTextComplete: fullTextComplete)
}

func parseXPost(_ value: JSON?, promoted: Bool = false, depth: Int = 0) -> XPost? {
    guard depth < 4, let root = value?["tweet"] ?? value,
        let id = root["rest_id"]?.string, let legacy = root["legacy"]
    else { return nil }
    let user = root["core"]?["user_results"]?["result"]
    guard
        let handle = user?["core"]?["screen_name"]?.string
            ?? user?["legacy"]?["screen_name"]?.string,
        handle.range(of: "^[A-Za-z0-9_]+$", options: .regularExpression) != nil
    else { return nil }
    let author = user?["core"]?["name"]?.string ?? user?["legacy"]?["name"]?.string ?? handle
    if let retweet = legacy["retweeted_status_result"]?["result"],
        var post = parseXPost(retweet, promoted: promoted, depth: depth + 1)
    {
        post.id = id
        post.repostedBy = author
        post.repostedByID = user?["rest_id"]?.string
        post.createdAt = parseWeiboDate(legacy["created_at"]?.string)
        return post
    }
    let note = root["note_tweet"]?["note_tweet_results"]?["result"]
    let entries = legacy["extended_entities"]?["media"]?.objects ?? []
    let media = parseXMedia(entries)
    let content = xPostContent(legacy, note: note, media: entries)
    let pictures = media.compactMap { if case .pic(let pic) = $0 { pic } else { nil } }
    let video = media.compactMap { if case .video(let video) = $0 { video } else { nil } }.first
    let quote = parseXPost(root["quoted_status_result"]?["result"], depth: depth + 1)
    let space = parseXSpace(root: root, legacy: legacy)
    return XPost(
        id: id, author: author, handle: handle,
        avatar: user?["avatar"]?["image_url"]?.url
            ?? user?["legacy"]?["profile_image_url_https"]?.url,
        text: content.text, createdAt: parseWeiboDate(legacy["created_at"]?.string), pictures: pictures,
        videoCover: video?.coverURL, videoURL: video?.streamURLs.first,
        quote: quote.map(XQuote.init),
        promoted: promoted,
        originalID: id,
        metrics: XMetrics(
            likes: Int(clamping: max(0, legacy["favorite_count"]?.int ?? 0)),
            reposts: Int(clamping: max(0, legacy["retweet_count"]?.int ?? 0)),
            replies: Int(clamping: max(0, legacy["reply_count"]?.int ?? 0)),
            liked: legacy["favorited"]?.bool == true, reposted: legacy["retweeted"]?.bool == true),
        replyTo: legacy["in_reply_to_status_id_str"]?.string, attachments: media,
        replyToHandles: content.replyToHandles,
        authorID: user?["rest_id"]?.string,
        sensitive: legacy["possibly_sensitive"]?.bool == true
            || entries.contains { media in
                ["adult_content", "graphic_violence", "other"].contains {
                    media["sensitive_media_warning"]?[$0]?.bool == true
                }
            },
        hashtags: parseXHashtags(note: note, legacy: legacy),
        spaceID: space.id, spaceTitle: space.title,
        spaceState: space.state,
        article: parseXArticle(root: root, legacy: legacy))
}

/// Hide only reply addressing and attachments that have another native presentation.
private func xPostContent(_ legacy: JSON, note: JSON?, media: [JSON]) -> (
    text: String, replyToHandles: [String]
) {
    let noteText = note?["text"]?.string
    var text = noteText ?? legacy["full_text"]?.string ?? ""
    var recipients: [String] = []
    if legacy["in_reply_to_status_id_str"]?.string != nil {
        if let handle = legacy["in_reply_to_screen_name"]?.string,
            handle.range(of: #"^[A-Za-z0-9_]{1,15}$"#, options: .regularExpression) != nil
        {
            recipients.append(handle)
        }
        // A long note has its own text and offsets, independent of the legacy preview.
        let range = (noteText != nil ? note?["display_text_range"] : legacy["display_text_range"])?.array
        if let range, range.count == 2, let start = range[0].int, let end = range[1].int,
            start > 0, start <= end, end <= (text as NSString).length
        {
            let prefix = (text as NSString).substring(to: Int(start))
            // Addressing contains ASCII handles and whitespace only; do not strip ordinary mentions.
            if prefix.range(of: #"^(?:@[A-Za-z0-9_]{1,15}\s+)+$"#, options: .regularExpression) != nil {
                recipients += prefix.split(whereSeparator: \.isWhitespace).map { String($0.dropFirst()) }
                text = (text as NSString).substring(from: Int(start))
            }
        }
    }
    for entry in media {
        let represented = parseXMedia([entry]).first
        let visible: Bool
        switch represented {
        case .pic: visible = true
        case .video(let video): visible = video.coverURL != nil || !video.streamURLs.isEmpty
        case nil: visible = false
        }
        guard visible, let url = entry["url"]?.string,
            !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { continue }
        // Match the whole attachment token, not every t.co link or a longer URL sharing its prefix.
        let cleaned = text.replacingOccurrences(
            of: #"(?<!\S)"# + NSRegularExpression.escapedPattern(for: url) + #"(?=\s|$)"#,
            with: "", options: .regularExpression)
        if cleaned != text { text = cleaned.trimmingCharacters(in: .whitespacesAndNewlines) }
    }
    // Keep links to media we cannot render, and never truncate long text using the range's end.
    let urls = noteText != nil ? note?["entity_set"]?["urls"] : legacy["entities"]?["urls"]
    for entity in urls?.objects ?? [] {
        if let short = entity["url"]?.string, !short.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            let expanded = entity["expanded_url"]?.string
        {
            text = text.replacingOccurrences(of: short, with: expanded)
        }
    }
    text = text.replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
        .replacingOccurrences(of: "&amp;", with: "&")
    var seen: Set<String> = []
    return (text, recipients.filter { seen.insert($0.lowercased()).inserted })
}

func parseXTimeline(_ json: JSON, previousCursor: String? = nil) throws -> Paged<XPost> {
    guard let instructions = json["data"]?["home"]?["home_timeline_urt"]?["instructions"]?.array
    else {
        throw WeiboCoreError.api("X 信息流格式已变化，请稍后更新应用")
    }
    return parseXEntries(instructions, previousCursor: previousCursor)
}

/// batch42（反馈8）：SearchTimeline 解析。多路径
/// 兜底（search_by_raw_query 层级改版时不整页报
/// 无法识别），instructions 交 parseXEntries。
func parseXSearchTimeline(_ json: JSON,
                          previousCursor: String? = nil) throws -> Paged<XPost> {
    let candidates: [JSON?] = [
        json["data"]?["search_by_raw_query"]?["search_timeline"]?["timeline"]?["instructions"],
        json["data"]?["search_by_raw_query"]?["search_timeline"]?["instructions"],
        json["data"]?["search_timeline"]?["timeline"]?["instructions"],
    ]
    for candidate in candidates {
        if let instructions = candidate?.array {
            return parseXEntries(instructions,
                                 previousCursor: previousCursor)
        }
    }
    throw WeiboCoreError.api("X 搜索格式已变化，请稍后更新应用")
}

/// batch59（反馈7）：Bookmarks 收藏时间线解析。多路径
/// 兜底（bookmark_timeline_v2 / bookmark_timeline 层级
/// 改版时不整页报无法识别），instructions 交
/// parseXEntries；结构对不上如实抛错，不冒充空收藏。
func parseXBookmarks(_ json: JSON,
                     previousCursor: String? = nil) throws -> Paged<XPost> {
    let candidates: [JSON?] = [
        json["data"]?["bookmark_timeline_v2"]?["timeline"]?["instructions"],
        json["data"]?["bookmark_timeline"]?["timeline"]?["instructions"],
        json["data"]?["bookmark_timeline_v2"]?["instructions"],
        json["data"]?["bookmark_timeline"]?["instructions"],
    ]
    for candidate in candidates {
        if let instructions = candidate?.array {
            return parseXEntries(instructions,
                                 previousCursor: previousCursor)
        }
    }
    throw WeiboCoreError.api("X 收藏格式已变化，请稍后更新应用")
}

func parseXEntries(_ instructions: [JSON], previousCursor: String?) -> Paged<XPost> {
    var posts: [XPost] = []
    var cursor: String?
    func item(_ content: JSON?, pinned: Bool = false) {
        if content?["cursorType"]?.string == "Bottom" { cursor = content?["value"]?.string }
        let candidate = content?["itemContent"] ?? content
        if var post = parseXPost(
            candidate?["tweet_results"]?["result"], promoted: candidate?["promotedMetadata"] != nil)
        {
            post.pinned = pinned
            posts.append(post)
        }
        for child in content?["items"]?.objects ?? [] {
            let nested = child["item"]?["itemContent"]
            if let post = parseXPost(
                nested?["tweet_results"]?["result"], promoted: nested?["promotedMetadata"] != nil)
            {
                posts.append(post)
            }
        }
    }
    for instruction in instructions {
        for entry in instruction["entries"]?.objects ?? [] { item(entry["content"]) }
        if let entry = instruction["entry"] {
            item(entry["content"], pinned: instruction["type"]?.string == "TimelinePinEntry")
        }
    }
    var seen: Set<String> = []
    // Filter before deduplication so a promoted placement cannot hide an organic copy.
    return Paged(
        items: (posts.filter(\.pinned) + posts.filter { !$0.pinned }).filter {
            !$0.promoted && seen.insert($0.id).inserted
        },
        nextCursor: cursor == previousCursor || cursor?.isEmpty == true ? nil : cursor)
}

/// queryId 自愈结果的持久化（包 B）：operation 名 → 配置 JSON 文本。
/// 只在 404/422 兜底成功后写入，启动时读入优先于打包快照。
final class XHealedSpecStore: @unchecked Sendable {
    private let lock = NSLock()
    private var specs: [String: JSON] = [:]
    private let defaultsKey = "x.healedOperationSpecs.v1"

    init() {
        if let saved = UserDefaults.standard.dictionary(forKey: defaultsKey)
            as? [String: String]
        {
            for (operation, text) in saved {
                if let parsed = JSON.parse(text), parsed["queryId"]?.string != nil {
                    specs[operation] = parsed
                }
            }
        }
    }

    func spec(for operation: String) -> JSON? {
        lock.lock()
        defer { lock.unlock() }
        return specs[operation]
    }

    func save(_ spec: JSON, for operation: String) {
        lock.lock()
        specs[operation] = spec
        let snapshot = specs.mapValues(\.text)
        lock.unlock()
        UserDefaults.standard.set(snapshot, forKey: defaultsKey)
    }
}

/// The web client's public protocol; no developer API key or aggregation server is involved.
final class XWebAPI: Sendable {
    private let session: URLSession
    private let spec: JSON
    private let throttle: RequestThrottle
    private let healedSpecs = XHealedSpecStore()
    init(
        spec: JSON, throttle: RequestThrottle = RequestThrottle(),
        configuration: URLSessionConfiguration = .ephemeral
    ) {
        self.spec = spec
        self.throttle = throttle
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration)
    }
    func verify(_ input: [String: String]) async throws -> StoredSession {
        var cookies = input
        guard !(cookies["auth_token"] ?? "").isEmpty, !(cookies["ct0"] ?? "").isEmpty else {
            throw WeiboCoreError.sessionExpired
        }
        // batch19（真机反馈4）：已登录却校验失败。旧判定只认
        // x.com/home HTML 里 "user_id":"<uid>" 一种写法，页面
        // 改版/转义后认不出。uid 来源放宽三路，任一命中后仍
        // 走下方 UserByRestId 服务端比对，不凭 Cookie 假成功：
        // 1) twid Cookie（u%3D<uid> / u=<uid>，登录后必下发）；
        // 2) home HTML 多种 user_id 写法（转义引号/数字值）；
        // 3) REST account/settings 拿 screen_name 再
        //    UserByScreenName 换 rest_id。
        var uid = Self.uidFromTwidCookie(cookies["twid"])
        if uid == nil,
            let home = try? await get(
                URL(string: "https://x.com/home")!, cookies: &cookies, api: false)
        {
            uid = Self.uidFromHomeHTML(home)
            // home 响应可能新下发 twid，再认一次。
            if uid == nil { uid = Self.uidFromTwidCookie(cookies["twid"]) }
        }
        if uid == nil,
            let settings = try? await rest(
                "account/settings", fields: [], cookies: &cookies),
            let screenName = settings["screen_name"]?.string,
            !screenName.isEmpty,
            let data = try? await query(
                "UserByScreenName",
                variables: .object([
                    "screen_name": .string(screenName),
                    "withSafetyModeUserFields": .bool(true),
                ]), cookies: &cookies)
        {
            uid = data["data"]?["user"]?["result"]?["rest_id"]?.string
        }
        guard let uid, !uid.isEmpty else {
            throw WeiboCoreError.api("尚未确认 X 登录，请完成网页登录后重试")
        }
        let data = try await query(
            "UserByRestId",
            variables: .object(["userId": .string(uid), "withSafetyModeUserFields": .bool(true)]),
            cookies: &cookies)
        let user = data["data"]?["user"]?["result"]
        guard user?["rest_id"]?.string == uid else { throw WeiboCoreError.sessionExpired }
        let name =
            user?["core"]?["name"]?.string ?? user?["legacy"]?["name"]?.string
            ?? user?["legacy"]?["screen_name"]?.string
        return StoredSession(
            account: Account(uid: uid, screenName: name), cookies: ["x.com": cookies])
    }

    /// twid Cookie 形如 u%3D123456 或 u=123456。
    private static func uidFromTwidCookie(_ twid: String?) -> String? {
        guard let twid, !twid.isEmpty else { return nil }
        let decoded = twid.removingPercentEncoding ?? twid
        guard decoded.hasPrefix("u=") else { return nil }
        let uid = String(decoded.dropFirst(2))
        return !uid.isEmpty && uid.allSatisfy(\.isNumber) ? uid : nil
    }

    /// home HTML 内嵌 JSON 的 user_id 多种写法：
    /// "user_id":"123" / \"user_id\":\"123\" / "user_id":123。
    private static func uidFromHomeHTML(_ home: String) -> String? {
        let pattern = #"\\?"user_id\\?"\s*:\s*\\?"?(\d+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
            let match = regex.firstMatch(
                in: home, range: NSRange(home.startIndex..., in: home)),
            let range = Range(match.range(at: 1), in: home)
        else { return nil }
        return String(home[range])
    }
    /// 首页时间线：forYou=false 关注（HomeLatestTimeline，
    /// chronological），forYou=true 为你（HomeTimeline，包 B）。
    /// 两者同鉴权、同响应结构，parseXTimeline 复用（promoted 已过滤）。
    /// HomeTimeline variables 取 fa0311/twitter-openapi placeholder
    /// 录制值（count/includePromotedContent/requestContext/
    /// seenTweetIds/withCommunity），features/fieldToggles 在
    /// x-web.json 同源录制；queryId 轮换由 query() 自愈兜底。
    func timeline(
        _ stored: StoredSession, cursor: String?, forYou: Bool = false,
        onCookies: (@Sendable (Cookies) async -> Void)? = nil
    ) async throws -> Paged<XPost> {
        var cookies = stored.cookies["x.com"] ?? [:]
        var variables: [String: JSON]
        if forYou {
            variables = [
                "count": .int(20), "includePromotedContent": .bool(true),
                "requestContext": .string(cursor == nil ? "launch" : "scroll"),
                "seenTweetIds": .array([]), "withCommunity": .bool(true),
            ]
        } else {
            variables = [
                "count": .int(20), "includePromotedContent": .bool(true),
                "latestControlAvailable": .bool(true), "withCommunity": .bool(true),
                "enableRanking": .bool(false),
                "requestContext": .string(cursor == nil ? "launch" : "scroll"),
                "seenTweetIds": .array([]),
            ]
        }
        if let cursor { variables["cursor"] = .string(cursor) }
        do {
            let result = try await query(
                forYou ? "HomeTimeline" : "HomeLatestTimeline",
                variables: .object(variables), cookies: &cookies)
            if cookies != stored.cookies["x.com"] { await onCookies?(["x.com": cookies]) }
            return try parseXTimeline(result, previousCursor: cursor)
        } catch {
            if cookies != stored.cookies["x.com"] { await onCookies?(["x.com": cookies]) }
            throw error
        }
    }
    func profile(
        _ stored: StoredSession, user: XProfileUser,
        onCookies: (@Sendable (Cookies) async -> Void)? = nil
    ) async throws -> XUserProfile {
        try await withSession(stored, onCookies: onCookies) { cookies in
            let operation: String
            let variables: [String: JSON]
            if let id = user.id, !id.isEmpty {
                operation = "UserByRestId"
                variables = ["userId": .string(id), "withSafetyModeUserFields": .bool(true)]
            } else if let handle = user.handle,
                handle.range(of: #"^[A-Za-z0-9_]{1,15}$"#, options: .regularExpression) != nil
            {
                operation = "UserByScreenName"
                variables = ["screen_name": .string(handle), "withSafetyModeUserFields": .bool(true)]
            } else {
                throw WeiboCoreError.api("用户地址无效")
            }
            return try parseXProfile(await query(operation, variables: .object(variables), cookies: &cookies))
        }
    }

    func relationship(
        _ stored: StoredSession, uid: String,
        onCookies: (@Sendable (Cookies) async -> Void)? = nil
    ) async throws -> XUserRelationship {
        try await withSession(stored, onCookies: onCookies) { cookies in
            try parseXRelationship(
                await rest(
                    "friendships/show", fields: [("source_id", stored.account.uid), ("target_id", uid)],
                    cookies: &cookies), source: stored.account.uid, target: uid)
        }
    }

    func changeRelationship(
        _ stored: StoredSession, uid: String, action: XUserAction,
        onCookies: (@Sendable (Cookies) async -> Void)? = nil,
        isCurrent: @Sendable @escaping () async -> Bool = { true }
    ) async throws -> XUserRelationship {
        try await withSession(stored, onCookies: onCookies) { cookies in
            guard uid != stored.account.uid else { throw WeiboCoreError.api("不能对自己执行此操作") }
            let endpoint: String
            var fields: [(String, String)] = [("user_id", uid)]
            switch action {
            case .follow(let enabled): endpoint = enabled ? "friendships/create" : "friendships/destroy"
            case .block(let enabled): endpoint = enabled ? "blocks/create" : "blocks/destroy"
            case .reposts(let enabled):
                endpoint = "friendships/update"
                fields.append(("retweets", enabled ? "true" : "false"))
            }
            let ack = try await rest(
                endpoint, fields: fields, cookies: &cookies, write: true, isCurrent: isCurrent)
            guard ack["id_str"]?.string == uid || ack["relationship"]?["target"]?["id_str"]?.string == uid
            else {
                throw WeiboCoreError.api(Self.writeUncertain)
            }
            let result = try parseXRelationship(
                await rest(
                    "friendships/show", fields: [("source_id", stored.account.uid), ("target_id", uid)],
                    cookies: &cookies, isCurrent: isCurrent), source: stored.account.uid, target: uid)
            let confirmed: Bool
            switch action {
            case .follow(let enabled):
                confirmed =
                    enabled ? result.following || result.requested : !result.following && !result.requested
            case .block(let enabled): confirmed = result.blocking == enabled
            case .reposts(let enabled): confirmed = result.showsReposts == enabled
            }
            guard confirmed else { throw WeiboCoreError.api(Self.writeUncertain) }
            return result
        }
    }

    private func rest(
        _ endpoint: String, fields: [(String, String)], cookies: inout [String: String],
        write: Bool = false, isCurrent: @Sendable @escaping () async -> Bool = { true }
    ) async throws -> JSON {
        let encoded = encodedPairs(fields.map { ($0.0, $0.1 as Any?) })
        let url = URL(string: "https://api.x.com/1.1/\(endpoint).json" + (write ? "" : "?\(encoded)"))!
        guard
            let json = JSON.parse(
                try await get(
                    url, cookies: &cookies, api: true, body: write ? encoded : nil,
                    isCurrent: isCurrent, contentType: "application/x-www-form-urlencoded"))
        else {
            throw WeiboCoreError.api(write ? Self.writeUncertain : "X 返回了无法识别的内容")
        }
        let errors = json["errors"]?.objects ?? []
        let code = errors.first?["code"]?.int ?? 0
        if [32, 89, 215].contains(code) { throw WeiboCoreError.sessionExpired }
        if code == 88 {
            await throttle.backOffMore()
            throw WeiboCoreError.rateLimited(status: 429)
        }
        guard errors.isEmpty else { throw WeiboCoreError.api("X 拒绝了请求，请在官方网页检查账号状态") }
        return json
    }

    func userPosts(
        _ stored: StoredSession, uid: String, cursor: String?,
        onCookies: (@Sendable (Cookies) async -> Void)? = nil
    ) async throws -> Paged<XPost> {
        try await withSession(stored, onCookies: onCookies) { cookies in
            var variables: [String: JSON] = [
                "userId": .string(uid), "count": .int(20), "includePromotedContent": .bool(true),
                "withQuickPromoteEligibilityTweetFields": .bool(true), "withVoice": .bool(true),
            ]
            if let cursor { variables["cursor"] = .string(cursor) }
            return try parseXUserPosts(
                await query("UserTweets", variables: .object(variables), cookies: &cookies),
                previousCursor: cursor)
        }
    }

    /// 我关注的用户一页（包 E 新接口）：GraphQL Following 是唯一
    /// 通道（REST friends/list 已退役，无兜底）。queryId/features
    /// 种子值录自 fa0311/twitter-openapi placeholder.json
    /// （2026-12-22，与包 B HomeTimeline 同源同法，见 x-web.json
    /// Following 条目）；variables 同录制形态（userId/count 20/
    /// includePromotedContent false/withGrokTranslatedBio），
    /// 分页带 cursor。queryId 轮换失效（404/422）走 query()
    /// 自愈拉 placeholder 更新重试一次；仍失效如实抛错，壳层
    /// 分区占位，不拖累其他平台。只读列表，不做批量取关。
    func following(
        _ stored: StoredSession, cursor: String?,
        onCookies: (@Sendable (Cookies) async -> Void)? = nil
    ) async throws -> Paged<XUserProfile> {
        try await relationships(
            stored, userID: stored.account.uid, followers: false,
            cursor: cursor, onCookies: onCookies)
    }

    /// 任意用户关注/粉丝一页（用户页计数点开）：GraphQL
    /// Following/Followers 同 variables 形态（userId 换目标），
    /// Followers 种子 queryId/features 录自 fa0311/twitter-openapi
    /// placeholder.json（2026-12-23，与 Following 同源），
    /// 失效走 query() 自愈；响应同形复用 parseXFollowing。
    func relationships(
        _ stored: StoredSession, userID: String, followers: Bool, cursor: String?,
        onCookies: (@Sendable (Cookies) async -> Void)? = nil
    ) async throws -> Paged<XUserProfile> {
        try await withSession(stored, onCookies: onCookies) { cookies in
            var variables: [String: JSON] = [
                "userId": .string(userID), "count": .int(20),
                "includePromotedContent": .bool(false),
                "withGrokTranslatedBio": .bool(true),
            ]
            if let cursor { variables["cursor"] = .string(cursor) }
            return try parseXFollowing(
                await query(
                    followers ? "Followers" : "Following",
                    variables: .object(variables), cookies: &cookies),
                previousCursor: cursor)
        }
    }

    func conversation(
        _ stored: StoredSession, id: String, cursor: String?,
        fetchArticleFullText: Bool = true,
        onCookies: (@Sendable (Cookies) async -> Void)? = nil
    ) async throws -> XConversation {
        try await withSession(stored, onCookies: onCookies) { cookies in
            var variables: [String: JSON] = [
                "focalTweetId": .string(id), "referrer": .string("home"),
                "with_rux_injections": .bool(false), "rankingMode": .string("Relevance"),
                "includePromotedContent": .bool(true), "withCommunity": .bool(true),
                "withQuickPromoteEligibilityTweetFields": .bool(true),
                "withBirdwatchNotes": .bool(true),
                "withVoice": .bool(true),
            ]
            if let cursor { variables["cursor"] = .string(cursor) }
            var convo = try parseXConversation(
                await query("TweetDetail", variables: .object(variables), cookies: &cookies),
                focalID: id,
                previousCursor: cursor)
            // batch49（反馈1）：文章帖全文不完整
            // （只有截断预览）时再拉全文合并，
            // 详情/翻译拿到真全文；补拉失败保留
            // 预览如实显示，不拖垮详情。
            if fetchArticleFullText,
               var focal = convo.post,
               let article = focal.article,
               !article.fullTextComplete,
               let fuller = await fetchFullArticle(
                   tweetID: id, articleID: article.articleID,
                   cookies: &cookies),
               fuller.textLength > article.textLength {
                focal.article = fuller
                convo = XConversation(
                    post: focal, replies: convo.replies,
                    ancestors: convo.ancestors)
            }
            return convo
        }
    }

    /// batch49（反馈1）：文章全文补拉多路兜底——
    /// TweetResultByRestId 按 wrapper tweet 拉
    /// （article.article_results.result 含
    /// plain_text/content_state），仍不完整再按
    /// article id 试 ArticleEntityResultByRestId。
    /// operation 不在打包规格时 query() 自愈拉
    /// placeholder 补规格（同 SearchTimeline）。
    /// 任一路失败返回 nil，不编造全文。
    private func fetchFullArticle(
        tweetID: String, articleID: String?,
        cookies: inout [String: String]
    ) async -> XArticleData? {
        var best: XArticleData?
        func consider(_ candidate: XArticleData?) {
            guard let candidate else { return }
            if best == nil
                || candidate.textLength > best!.textLength {
                best = candidate
            }
        }
        if let json = try? await query(
            "TweetResultByRestId",
            variables: .object([
                "tweetId": .string(tweetID),
                "withCommunity": .bool(false),
                "includePromotedContent": .bool(false),
                "withVoice": .bool(false),
            ]), cookies: &cookies) {
            let result = json["data"]?["tweetResult"]?["result"]
                ?? json["data"]?["tweet_result"]?["result"]
            if let post = parseXPost(result) {
                consider(post.article)
            }
            consider(Self.findArticle(in: json))
        }
        if best?.fullTextComplete != true,
           let articleID, !articleID.isEmpty {
            for variables: [String: JSON] in [
                ["articleEntityId": .string(articleID)],
                ["articleId": .string(articleID)],
            ] {
                guard let json = try? await query(
                    "ArticleEntityResultByRestId",
                    variables: .object(variables),
                    cookies: &cookies) else { continue }
                consider(Self.findArticle(in: json))
                if best?.fullTextComplete == true { break }
            }
        }
        return best
    }

    /// 在任意响应里递归找文章对象（含 plain_text/
    /// content_state/title+preview_text），交给
    /// parseXArticle 同口径解析。
    private static func findArticle(in json: JSON)
        -> XArticleData?
    {
        var best: XArticleData?
        func walk(_ value: JSON, depth: Int) {
            guard depth < 12 else { return }
            if let object = value.object {
                let looksArticle =
                    object["plain_text"] != nil
                    || object["plainText"] != nil
                    || object["full_text"] != nil
                    || object["content_state"] != nil
                    || (object["title"] != nil
                        && object["preview_text"] != nil)
                if looksArticle,
                   let parsed = parseXArticle(
                       root: .object(["article": value]),
                       legacy: .object([:])),
                   best == nil
                    || parsed.textLength > best!.textLength {
                    best = parsed
                }
                for child in object.values {
                    walk(child, depth: depth + 1)
                }
            } else if let array = value.array {
                for child in array {
                    walk(child, depth: depth + 1)
                }
            }
        }
        walk(json, depth: 0)
        return best
    }

    /// batch42（反馈8）：X 搜索失败「无法识别内容」根因——
    /// 旧走 1.1 REST search/tweets，该端点已被 X 关闭/
    /// 返回非 JSON，rest() 解析失败统一报无法识别。
    /// 改 GraphQL SearchTimeline（与信息流同通道）：
    /// queryId/features 内嵌 x-web.json 兜底，404/422
    /// 经 query() 自愈拉 placeholder.json 更新重试；
    /// 结果 data.search_by_raw_query.search_timeline
    /// .timeline.instructions 复用 parseXEntries 解析
    /// （含游标/去重/过滤推广）。
    func search(
        _ stored: StoredSession, query rawQuery: String, cursor: String?,
        onCookies: (@Sendable (Cookies) async -> Void)? = nil
    ) async throws -> Paged<XPost> {
        try await withSession(stored, onCookies: onCookies) { cookies in
            var variables: [String: JSON] = [
                "rawQuery": .string(rawQuery), "count": .int(20),
                "querySource": .string("typed_query"),
                "product": .string("Latest"),
            ]
            if let cursor { variables["cursor"] = .string(cursor) }
            return try parseXSearchTimeline(
                await query("SearchTimeline",
                            variables: .object(variables),
                            cookies: &cookies, webAPI: true),
                previousCursor: cursor)
        }
    }

    /// batch59（反馈7）：Bookmarks GraphQL 收藏列表。
    /// operation 不在打包规格时 query() 自愈拉
    /// placeholder 补 queryId/features（同
    /// SearchTimeline 先例）；仍失败如实抛错。
    func bookmarks(
        _ stored: StoredSession, cursor: String?,
        onCookies: (@Sendable (Cookies) async -> Void)? = nil
    ) async throws -> Paged<XPost> {
        try await withSession(stored, onCookies: onCookies) { cookies in
            var variables: [String: JSON] = [
                "count": .int(20),
                "includePromotedContent": .bool(false),
            ]
            if let cursor { variables["cursor"] = .string(cursor) }
            return try parseXBookmarks(
                await query("Bookmarks",
                            variables: .object(variables),
                            cookies: &cookies, webAPI: true),
                previousCursor: cursor)
        }
    }

    /// batch59（反馈7）：CreateBookmark/DeleteBookmark
    /// mutation（variables=tweet_id，成功回
    /// tweet_bookmark_create/delete == "Done"）；
    /// 回执对不上如实报未确认，不假成功。
    func setBookmarked(
        _ stored: StoredSession, id: String, bookmarked: Bool,
        onCookies: (@Sendable (Cookies) async -> Void)? = nil,
        isCurrent: @Sendable @escaping () async -> Bool = { true }
    ) async throws {
        try await withSession(stored, onCookies: onCookies) { cookies in
            let result = try await query(
                bookmarked ? "CreateBookmark" : "DeleteBookmark",
                variables: .object(["tweet_id": .string(id)]),
                cookies: &cookies, write: true, webAPI: true,
                isCurrent: isCurrent)
            let ack = result["data"]?[
                bookmarked ? "tweet_bookmark_create"
                           : "tweet_bookmark_delete"]?.string
            guard ack == "Done" else {
                throw WeiboCoreError.api(Self.writeUncertain)
            }
        }
    }

    /// batch59（反馈8）：平台拉黑列表（1.1 blocks/list，
    /// 与 blocks/create 同通道）。users[] 为 legacy 用户
    /// 对象，防御式解析；端点失效/形状变化如实抛错，
    /// 「我的屏蔽」标注拉不到，不编造名单。
    func blockedUsers(
        _ stored: StoredSession, cursor: String?,
        onCookies: (@Sendable (Cookies) async -> Void)? = nil
    ) async throws -> Paged<XUserProfile> {
        try await withSession(stored, onCookies: onCookies) { cookies in
            let json = try await rest(
                "blocks/list",
                fields: [
                    ("cursor", cursor ?? "-1"), ("count", "20"),
                    ("skip_status", "true"),
                    ("include_entities", "false"),
                ],
                cookies: &cookies)
            guard let users = json["users"]?.array else {
                throw WeiboCoreError.api(
                    "X 拉黑列表格式已变化，请稍后更新应用")
            }
            var seen = Set<String>()
            let profiles: [XUserProfile] = users.compactMap { user in
                guard let id = user["id_str"]?.string
                        ?? user["id"]?.string,
                      let handle = user["screen_name"]?.string,
                      handle.range(
                        of: "^[A-Za-z0-9_]{1,15}$",
                        options: .regularExpression) != nil,
                      seen.insert(id).inserted
                else { return nil }
                return XUserProfile(
                    user: XProfileUser(
                        id: id, handle: handle,
                        name: user["name"]?.string ?? handle,
                        avatar: user["profile_image_url_https"]?.url),
                    description: user["description"]?.string,
                    coverURL: nil, location: nil,
                    followers: nil, following: nil, posts: nil,
                    followsYou: false, followed: false,
                    verified: user["verified"]?.bool == true,
                    protected: false)
            }
            let next = json["next_cursor_str"]?.string
            return Paged(
                items: profiles,
                nextCursor: profiles.isEmpty || next == nil
                    || next == "0" || next == cursor ? nil : next)
        }
    }

    /// batch42（反馈9）：Space 播放流解析。GraphQL
    /// AudioSpaceById（withReplays）取 metadata.media_key
    /// 与回放可用性，再 1.1 live_video_stream/status/
    /// <media_key> 取 source 回放 m3u8（noRedirectPlaybackUrl
    /// 优先、location 兜底）。已结束且未开回放如实报错，
    /// 不拿直播流冒充。queryId 内嵌 x-web.json，
    /// 404/422 经 query() 自愈更新（同 SearchTimeline）。
    func audioSpacePlaybackURL(
        _ stored: StoredSession, spaceID: String,
        onCookies: (@Sendable (Cookies) async -> Void)? = nil
    ) async throws -> URL {
        try await withSession(stored, onCookies: onCookies) { cookies in
            let json = try await query(
                "AudioSpaceById",
                variables: .object([
                    "id": .string(spaceID),
                    "isMetatagsQuery": .bool(false),
                    "withReplays": .bool(true),
                    "withListeners": .bool(false),
                ]),
                cookies: &cookies)
            let metadata = json["data"]?["audioSpace"]?["metadata"]
            guard let metadata else {
                throw WeiboCoreError.api("该 Space 不存在或当前账号无权查看")
            }
            let state = metadata["state"]?.string?.lowercased() ?? ""
            if ["ended", "complete", "completed"].contains(state),
               metadata["is_space_available_for_replay"]?.bool != true {
                throw WeiboCoreError.api("该 Space 已结束且未开启录制回放")
            }
            if ["notstarted", "scheduled"].contains(state) {
                throw WeiboCoreError.api("该 Space 尚未开始")
            }
            guard let mediaKey = metadata["media_key"]?.string,
                  !mediaKey.isEmpty else {
                throw WeiboCoreError.api("该 Space 没有可播放的回放流")
            }
            let stream = try await rest(
                "live_video_stream/status/\(mediaKey)",
                fields: [], cookies: &cookies)
            let source = stream["source"]
            guard let text = source?["noRedirectPlaybackUrl"]?.string
                    ?? source?["location"]?.string,
                  let url = URL(string: text),
                  url.scheme == "https" || url.scheme == "http"
            else {
                throw WeiboCoreError.api("该 Space 回放地址不可用")
            }
            return url
        }
    }

    /// 趋势（1.1 trends/place，woeid=1 全球）。同上，失败抛错由壳层占位。
    func trends(
        _ stored: StoredSession,
        onCookies: (@Sendable (Cookies) async -> Void)? = nil
    ) async throws -> [String] {
        try await withSession(stored, onCookies: onCookies) { cookies in
            let json = try await rest(
                "trends/place", fields: [("id", "1")], cookies: &cookies)
            let trends = json.array?.first?["trends"]?.objects ?? []
            var seen: Set<String> = []
            return trends.compactMap { $0["name"]?.string }
                .filter { seen.insert($0).inserted }
        }
    }

    func like(
        _ stored: StoredSession, id: String, liked: Bool,
        onCookies: (@Sendable (Cookies) async -> Void)? = nil,
        isCurrent: @Sendable @escaping () async -> Bool = { true }
    ) async throws {
        try await withSession(stored, onCookies: onCookies) { cookies in
            let result = try await query(
                liked ? "FavoriteTweet" : "UnfavoriteTweet",
                variables: .object(["tweet_id": .string(id)]),
                cookies: &cookies, write: true, isCurrent: isCurrent)
            guard result["data"]?[liked ? "favorite_tweet" : "unfavorite_tweet"]?.string == "Done"
            else {
                throw WeiboCoreError.api(Self.writeUncertain)
            }
        }
    }

    func repost(
        _ stored: StoredSession, id: String, reposted: Bool,
        onCookies: (@Sendable (Cookies) async -> Void)? = nil,
        isCurrent: @Sendable @escaping () async -> Bool = { true }
    ) async throws {
        try await withSession(stored, onCookies: onCookies) { cookies in
            let result = try await query(
                reposted ? "CreateRetweet" : "DeleteRetweet",
                variables: .object([
                    reposted ? "tweet_id" : "source_tweet_id": .string(id),
                    "dark_request": .bool(false),
                ]), cookies: &cookies, write: true, isCurrent: isCurrent)
            let acknowledged =
                reposted
                ? result["data"]?["create_retweet"]?["retweet_results"]?["result"]?["rest_id"]?
                    .string
                    != nil
                : result["data"]?["unretweet"]?["source_tweet_results"]?["result"]?["rest_id"]?
                    .string == id
            guard acknowledged else { throw WeiboCoreError.api(Self.writeUncertain) }
        }
    }

    /// batch37：发私信（网页端 POST /i/api/1.1/dm/new2.json，
    /// conversation_id 为双方 id 升序拼接，request_id 防重；
    /// X 正在迁加密 Chat，旧端点若被关如实抛错不假成功）。
    func sendDirectMessage(
        _ stored: StoredSession, recipientID: String, text: String,
        onCookies: (@Sendable (Cookies) async -> Void)? = nil
    ) async throws {
        try await withSession(stored, onCookies: onCookies) { cookies in
            let own = stored.account.uid
            guard recipientID != own else {
                throw WeiboCoreError.api("不能给自己发私信")
            }
            let pair = [own, recipientID].sorted {
                (Int64($0) ?? 0) < (Int64($1) ?? 0)
            }
            let payload = JSON.object([
                "conversation_id": .string(pair.joined(separator: "-")),
                "recipient_ids": .bool(false),
                "request_id": .string(UUID().uuidString),
                "text": .string(text),
                "cards_platform": .string("Web-12"),
                "include_cards": .int(1),
                "include_quote_count": .bool(true),
                "dm_users": .bool(false),
            ])
            let raw = try await get(
                URL(string: "https://x.com/i/api/1.1/dm/new2.json")!,
                cookies: &cookies, api: true, body: payload.text)
            guard let json = JSON.parse(raw) else {
                throw WeiboCoreError.api(Self.writeUncertain)
            }
            let errors = json["errors"]?.objects ?? []
            if !errors.isEmpty {
                throw WeiboCoreError.api(
                    "X 拒绝了私信发送，请在官方网页检查账号状态")
            }
        }
    }

    private func withSession<T: Sendable>(
        _ stored: StoredSession, onCookies: (@Sendable (Cookies) async -> Void)?,
        action: (inout [String: String]) async throws -> T
    ) async throws -> T {
        var cookies = stored.cookies["x.com"] ?? [:]
        guard !(cookies["auth_token"] ?? "").isEmpty, !(cookies["ct0"] ?? "").isEmpty else {
            throw WeiboCoreError.sessionExpired
        }
        do {
            let value = try await action(&cookies)
            if cookies != stored.cookies["x.com"] { await onCookies?(["x.com": cookies]) }
            return value
        } catch {
            if cookies != stored.cookies["x.com"] { await onCookies?(["x.com": cookies]) }
            throw error
        }
    }

    /// GraphQL 查询入口，带 queryId 自愈（包 B）：打包的 x-web.json
    /// queryId 约 2–4 周轮换，请求遇 404/422（operation 已失效）
    /// 时拉 fa0311/twitter-openapi placeholder.json（社区录制的
    /// 真实前端请求）更新该 operation 的 queryId/features/
    /// fieldToggles 并重试一次。仅兜底：启动不拉、不覆盖，
    /// 平时零额外请求；全部 operation 共用此机制。拉取失败或
    /// 录制值与当前相同则如实抛原错，不拖累其他平台/操作。
    /// 自愈结果持久化，下次启动直接用新值（仍只在失效时再更新）。
    private func query(
        _ operation: String, variables: JSON, cookies: inout [String: String], write: Bool = false,
        webAPI: Bool = false,
        isCurrent: @Sendable @escaping () async -> Bool = { true }
    ) async throws
        -> JSON
    {
        // batch42（反馈8）：打包配置缺该 operation 时
        // 先拉 placeholder 补规格再请求（SearchTimeline
        // 此前不在观测配置里，旧代码因此绕道死端点）。
        if effectiveSpec(operation) == nil,
           let healed = await refreshOperationSpec(operation) {
            return try await queryOnce(
                operation, variables: variables, cookies: &cookies,
                write: write, webAPI: webAPI,
                isCurrent: isCurrent, specOverride: healed)
        }
        do {
            return try await queryOnce(
                operation, variables: variables, cookies: &cookies,
                write: write, webAPI: webAPI, isCurrent: isCurrent)
        } catch let error as WeiboCoreError {
            guard case .api(_, let status) = error,
                  status == 404 || status == 422 || status == 500
            else { throw error }
            // batch44（反馈8）：X 搜索 404——
            // SearchTimeline 在 api.x.com GET 通道
            // 已失效，网页端实际走 x.com/i/api/graphql
            // POST。自愈拉新规格重试；仍 404 时换另一
            // 通道再试，不直接把 404 抛给用户。
            if let healed = await refreshOperationSpec(operation) {
                do {
                    return try await queryOnce(
                        operation, variables: variables,
                        cookies: &cookies, write: write,
                        webAPI: webAPI, isCurrent: isCurrent,
                        specOverride: healed)
                } catch let retryError as WeiboCoreError {
                    guard case .api(_, let retryStatus) = retryError,
                          retryStatus == 404 || retryStatus == 422
                    else { throw retryError }
                }
            }
            return try await queryOnce(
                operation, variables: variables, cookies: &cookies,
                write: write, webAPI: !webAPI, isCurrent: isCurrent)
        }
    }

    private func queryOnce(
        _ operation: String, variables: JSON, cookies: inout [String: String], write: Bool = false,
        webAPI: Bool = false,
        isCurrent: @Sendable @escaping () async -> Bool = { true },
        specOverride: JSON? = nil
    ) async throws
        -> JSON
    {
        guard let operationSpec = specOverride ?? effectiveSpec(operation),
            let queryID = operationSpec["queryId"]?.string
        else { throw WeiboCoreError.api("X 接口配置不可用") }
        // batch44（反馈8）：webAPI 走网页端通道
        // x.com/i/api/graphql POST（SearchTimeline
        // 实际通道）；其余走 api.x.com GET。
        var url = URLComponents(string: webAPI
            ? "https://x.com/i/api/graphql/\(queryID)/\(operation)"
            : "https://api.x.com/graphql/\(queryID)/\(operation)")!
        var body: String?
        if write || webAPI {
            var payload: [String: JSON] = ["variables": variables, "queryId": .string(queryID)]
            if let features = operationSpec["features"] { payload["features"] = features }
            if let toggles = operationSpec["fieldToggles"] {
                payload["fieldToggles"] = toggles
            }
            body = JSON.object(payload).text
        } else {
            url.queryItems = [URLQueryItem(name: "variables", value: variables.text)]
            if let features = operationSpec["features"] {
                url.queryItems?.append(URLQueryItem(name: "features", value: features.text))
            }
            if let toggles = operationSpec["fieldToggles"] {
                url.queryItems?.append(URLQueryItem(name: "fieldToggles", value: toggles.text))
            }
        }
        guard
            let json = JSON.parse(
                try await get(
                    url.url!, cookies: &cookies, api: true, body: body,
                    isWrite: write, isCurrent: isCurrent))
        else { throw WeiboCoreError.api(write ? Self.writeUncertain : "X 返回了无法识别的内容") }
        let errors = json["errors"]?.objects ?? []
        let code = errors.first?["code"]?.int ?? 0
        if [32, 89, 215].contains(code) { throw WeiboCoreError.sessionExpired }
        if code == 88 {
            await throttle.backOffMore()
            throw WeiboCoreError.rateLimited(status: 429)
        }
        if !errors.isEmpty, write || json["data"] == nil {
            let message: String
            switch code {
            case 186: message = "内容超过 X 的长度限制，请缩短后重试"
            case 187: message = "X 提示内容重复，请先刷新确认是否已发送"
            case 226: message = "X 暂时限制了这次操作，请在官方网页检查账号状态"
            default: message = write ? "X 未确认这次操作，请刷新帖子检查状态" : "X 暂时无法读取，请在官方网页检查账号状态"
            }
            throw WeiboCoreError.api(message)
        }
        return json
    }

    /// 当前生效的 operation 配置：自愈持久化值优先，否则打包快照。
    private func effectiveSpec(_ operation: String) -> JSON? {
        healedSpecs.spec(for: operation) ?? spec["operations"]?[operation]
    }

    /// 拉 placeholder.json 更新单个 operation。只取 queryId/
    /// features/fieldToggles 并与当前配置合并（录制缺 features
    /// 时保留旧 features）；queryId 与当前相同视为无更新返回 nil，
    /// 避免无意义重试（写操作尤其）。请求不带任何账号凭据。
    private func refreshOperationSpec(_ operation: String) async -> JSON? {
        let url = URL(
            string:
                "https://raw.githubusercontent.com/fa0311/twitter-openapi/refs/heads/main/src/config/placeholder.json"
        )!
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue(browserUserAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: request),
            let http = response as? HTTPURLResponse, http.statusCode == 200,
            let entry = JSON.parse(data)?[operation],
            let queryID = entry["queryId"]?.string, !queryID.isEmpty
        else { return nil }
        var merged = effectiveSpec(operation)?.object ?? [:]
        // batch44：queryId 相同但 features 已变也算
        // 更新（X 收紧 feature 校验时旧 features 会
        // 500，此前同 id 直接放弃自愈）。
        let sameID = merged["queryId"]?.string == queryID
        let sameFeatures = merged["features"]?.text
            == entry["features"]?.text
        guard !(sameID && sameFeatures) else { return nil }
        merged["queryId"] = .string(queryID)
        if let features = entry["features"], features.isObject {
            merged["features"] = features
        }
        if let toggles = entry["fieldToggles"], toggles.isObject {
            merged["fieldToggles"] = toggles
        }
        let healed = JSON.object(merged)
        healedSpecs.save(healed, for: operation)
        return healed
    }

    private func get(
        _ url: URL, cookies: inout [String: String], api: Bool, body: String? = nil,
        isWrite: Bool = true,
        isCurrent: @Sendable @escaping () async -> Bool = { true }, contentType: String = "application/json"
    ) async throws -> String {
        guard url.scheme == "https", ["x.com", "api.x.com"].contains(url.host ?? "") else {
            throw WeiboCoreError.api("无效的 X 请求地址")
        }
        var request = URLRequest(url: url, timeoutInterval: 25)
        request.setValue(browserUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("https://x.com/", forHTTPHeaderField: "Referer")
        request.setValue(
            cookies.filter {
                !$0.key.contains("\n") && !$0.value.contains("\n") && !$0.value.contains("\r")
            }
            .sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "; "),
            forHTTPHeaderField: "Cookie")
        if api {
            request.setValue("Bearer \(Self.webBearer)", forHTTPHeaderField: "Authorization")
            request.setValue(cookies["ct0"], forHTTPHeaderField: "x-csrf-token")
            request.setValue("OAuth2Session", forHTTPHeaderField: "x-twitter-auth-type")
            request.setValue("yes", forHTTPHeaderField: "x-twitter-active-user")
            request.setValue("zh-cn", forHTTPHeaderField: "x-twitter-client-language")
        }
        if let body {
            request.httpMethod = "POST"
            request.httpBody = Data(body.utf8)
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }
        // batch12 H15: acquire throws CancellationError when
        // cancelled while queued; request was never sent and
        // no slot is held, so no release pairs with the throw.
        try await throttle.acquire()
        defer { Task { await throttle.release() } }
        try Task.checkCancellation()
        guard await isCurrent() else { throw WeiboCoreError.api("账号已变更，操作已取消") }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request, delegate: NoXRedirects())
        } catch {
            if body != nil, isWrite { throw WeiboCoreError.api(Self.writeUncertain) }
            throw WeiboCoreError.isCancellation(error) ? WeiboCoreError.cancelled : WeiboCoreError.network
        }
        guard let http = response as? HTTPURLResponse else { throw WeiboCoreError.network }
        if (200...299).contains(http.statusCode),
            let fields = http.allHeaderFields as? [String: String]
        {
            for cookie in HTTPCookie.cookies(withResponseHeaderFields: fields, for: url) {
                let domain = cookie.domain.trimmingCharacters(in: CharacterSet(charactersIn: "."))
                if domain == "x.com" || domain == "api.x.com" {
                    if let expiry = cookie.expiresDate, expiry <= Date() {
                        cookies.removeValue(forKey: cookie.name)
                    } else {
                        cookies[cookie.name] = cookie.value
                    }
                }
            }
        }
        switch http.statusCode {
        case 200...299: return String(decoding: data, as: UTF8.self)
        case 401: throw WeiboCoreError.sessionExpired
        case 429:
            await throttle.backOffMore()
            throw WeiboCoreError.rateLimited(status: 429)
        case 403: throw WeiboCoreError.api("X 拒绝了请求，请在官方网页检查登录或安全验证", status: 403)
        case 300...399: throw WeiboCoreError.api("请完成 X 官方网页登录后重试")
        default:
            throw WeiboCoreError.api(
                body != nil && isWrite && http.statusCode >= 500
                    ? Self.writeUncertain : "X 请求失败（\(http.statusCode)）",
                status: http.statusCode)
        }
    }
    static let writeUncertain = "操作结果未确认，请先刷新页面检查，避免重复发送"
    private static let webBearer =
        "AAAAAAAAAAAAAAAAAAAAANRILgAAAAAAnNwIzUejRCOuH5E6I8xnZz4puTs%3D1Zv7ttfk8LF81IUq16cHjhLTvJu4FA33AGWWjCpTnA"
}

/// 1.1 REST 搜索结果解析（legacy status 格式，与 GraphQL legacy 字段同名
/// 但 user 在顶层、媒体在 extended_entities）。转发/引用递归一层起。
func parseXLegacySearch(_ json: JSON, previousCursor: String?) -> Paged<XPost> {
    let items = (json["statuses"]?.objects ?? []).compactMap { parseXLegacyPost($0) }
    var cursor: String?
    if let next = json["search_metadata"]?["next_results"]?.string,
        let range = next.range(of: #"max_id=(\d+)"#, options: .regularExpression)
    {
        cursor = String(next[range].dropFirst("max_id=".count))
    }
    var seen: Set<String> = []
    return Paged(
        items: items.filter { seen.insert($0.id).inserted },
        nextCursor: cursor == previousCursor || items.isEmpty ? nil : cursor)
}

func parseXLegacyPost(_ value: JSON?, depth: Int = 0) -> XPost? {
    guard depth < 4, let root = value,
        let id = root["id_str"]?.string,
        let user = root["user"],
        let handle = user["screen_name"]?.string,
        handle.range(of: "^[A-Za-z0-9_]+$", options: .regularExpression) != nil
    else { return nil }
    let author = user["name"]?.string ?? handle
    if var post = parseXLegacyPost(root["retweeted_status"], depth: depth + 1) {
        post.id = id
        post.repostedBy = author
        post.repostedByID = user["id_str"]?.string
        post.createdAt = parseWeiboDate(root["created_at"]?.string)
        return post
    }
    let entries = root["extended_entities"]?["media"]?.objects
        ?? root["entities"]?["media"]?.objects ?? []
    let media = parseXMedia(entries)
    let pictures = media.compactMap { if case .pic(let pic) = $0 { pic } else { nil } }
    let video = media.compactMap { if case .video(let video) = $0 { video } else { nil } }.first
    let quote = parseXLegacyPost(root["quoted_status"], depth: depth + 1)
    var text = root["full_text"]?.string ?? root["text"]?.string ?? ""
    // 媒体 t.co 链接已由媒体区呈现，去掉尾随附件 token（同 GraphQL 路径）。
    for entry in entries {
        if let url = entry["url"]?.string {
            text = text.replacingOccurrences(
                of: #"(?<!\S)"# + NSRegularExpression.escapedPattern(for: url) + #"(?=\s|$)"#,
                with: "", options: .regularExpression)
        }
    }
    text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        .replacingOccurrences(of: "&lt;", with: "<")
        .replacingOccurrences(of: "&gt;", with: ">")
        .replacingOccurrences(of: "&amp;", with: "&")
    return XPost(
        id: id, author: author, handle: handle,
        avatar: user["profile_image_url_https"]?.url,
        text: text, createdAt: parseWeiboDate(root["created_at"]?.string),
        pictures: pictures,
        videoCover: video?.coverURL, videoURL: video?.streamURLs.first,
        quote: quote.map(XQuote.init),
        originalID: id,
        metrics: XMetrics(
            likes: Int(clamping: max(0, root["favorite_count"]?.int ?? 0)),
            reposts: Int(clamping: max(0, root["retweet_count"]?.int ?? 0)),
            replies: Int(clamping: max(0, root["reply_count"]?.int ?? 0)),
            liked: root["favorited"]?.bool == true,
            reposted: root["retweeted"]?.bool == true),
        replyTo: root["in_reply_to_status_id_str"]?.string,
        attachments: media,
        replyToHandles: root["in_reply_to_screen_name"]?.string.map { [$0] } ?? [],
        authorID: user["id_str"]?.string,
        sensitive: root["possibly_sensitive"]?.bool == true
            || entries.contains { entry in
                ["adult_content", "graphic_violence", "other"].contains {
                    entry["sensitive_media_warning"]?[$0]?.bool == true
                }
            },
        hashtags: parseXHashtags(root["entities"]),
        article: parseXArticle(root: root, legacy: root))
}

private final class NoXRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) { completionHandler(nil) }
}
