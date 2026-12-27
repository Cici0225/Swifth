import Foundation

// Swifth 知乎 Core 迁入（batch10）：源 Cici0225/Swift@42a7462 Modules/Zhihu/ZhihuPlusPlus，
// 逐文件核对后改写（内部类型加 Zhihu 前缀防模块内撞名、Swift 6 隔离）；发布不迁。
/// 知乎接口集合，地址与 include 参数取自 Android 版各 ViewModel。
enum ZhihuAPI {
    static var client: ZhihuClient { .shared }

    /// batch11：URL 路径段一律 percentEncode（id/token 来自
    /// 服务端数据与统一层透传，含 / ? # 等字符时不得改写路径结构）。
    private static func seg(_ value: String) -> String {
        ZhihuClient.percentEncode(value)
    }

    // run47 第12项：补 target.question 两计数，话题卡
    // 回答数/关注数 feed 阶段即有值（解析见 ZhihuFeedTarget）。
    // batch55（反馈1）：补 thumbnail/thumbnails，
    // 问题页首图图标此前请求不到图字段。
    static let feedInclude = "data[*].content,excerpt,headline,thumbnail,thumbnails,target.author.badge_v2,target.question.answer_count,target.question.follower_count"
    static let answerInclude = "content,paid_info,can_comment,excerpt,thanks_count,voteup_count,comment_count,visited_count,reaction,ip_info,relationship.voting,relationship.is_favorited,question.author,question.answer_count,question.follower_count,favlists_count,created_time,updated_time"
    static let articleInclude = "content,paid_info,can_comment,excerpt,thanks_count,voteup_count,comment_count,visited_count,relationship,ip_info,relationship.vote,relationship.is_favorited,favlists_count,created,updated"
    static let questionInclude = "read_count,visit_count,answer_count,voteup_count,comment_count,follower_count,detail,excerpt,author,relationship.is_following,topics"
    static let memberInclude = "follower_count,following_count,answer_count,articles_count,voteup_count,description,headline,is_following,ip_info,cover_url,avatar_url_template"

    // MARK: 列表地址

    static let hotListURL = "https://www.zhihu.com/api/v3/feed/topstory/hot-lists/total?limit=50&mobile=true"

    static func questionFeedsURL(_ id: String, order: String) -> String {
        "https://www.zhihu.com/api/v4/questions/\(seg(id))/feeds?limit=20&order=\(ZhihuClient.percentEncode(order))"
    }

    static func rootCommentsURL(kind: ZhihuContentKind, id: String, order: String) -> String {
        "https://www.zhihu.com/api/v4/comment_v5/\(kind.commentResource)/\(seg(id))/root_comment?order_by=\(ZhihuClient.percentEncode(order))"
    }

    static func childCommentsURL(_ commentID: String) -> String {
        "https://www.zhihu.com/api/v4/comment_v5/comment/\(seg(commentID))/child_comment"
    }

    static func memberContentURL(_ token: String, kind: ZhihuContentKind) -> String {
        let resource = kind == .article ? "articles" : "answers"
        return "https://www.zhihu.com/api/v4/members/\(seg(token))/\(resource)?sort_by=created"
    }

    static func searchURL(_ query: String) -> String {
        let params: [(String, String)] = [
            ("gk_version", "gz-gaokao"),
            ("t", "general"),
            ("q", query),
            ("correction", "1"),
            ("offset", "0"),
            ("limit", "20"),
            ("search_source", "Normal"),
            ("show_all_topics", "0"),
        ]
        let query = params.map { "\($0.0)=\(ZhihuClient.percentEncode($0.1))" }.joined(separator: "&")
        return "https://www.zhihu.com/api/v4/search_v3?\(query)"
    }

    // MARK: 详情

    static func contentDetail(kind: ZhihuContentKind, id: String) async throws -> ZhihuContentDetail {
        let json: ZhihuJSONValue
        switch kind {
        case .answer:
            json = try await client.json(.get, "https://www.zhihu.com/api/v4/answers/\(seg(id))", include: answerInclude)
        case .article:
            json = try await client.json(.get, "https://www.zhihu.com/api/v4/articles/\(seg(id))", include: articleInclude)
        default:
            throw ZhihuHTTPError(message: "不支持的内容类型")
        }
        return ZhihuContentDetail(kind: kind, json: json)
    }

    static func question(_ id: String) async throws -> ZhihuQuestionDetail {
        ZhihuQuestionDetail(json: try await client.json(.get, "https://www.zhihu.com/api/v4/questions/\(seg(id))", include: questionInclude))
    }

    static func pin(_ id: String) async throws -> ZhihuPinDetail {
        ZhihuPinDetail(json: try await client.json(.get, "https://www.zhihu.com/api/v4/pins/\(seg(id))", include: "topics"))
    }

    static func people(_ token: String) async throws -> ZhihuPeopleProfile {
        ZhihuPeopleProfile(json: try await client.json(.get, "https://www.zhihu.com/api/v4/members/\(seg(token))", include: memberInclude))
    }

    static func hotSearch() async throws -> [String] {
        let json = try await client.json(.get, "https://www.zhihu.com/api/v4/search/hot_search")
        return json["hot_search_queries"].array.compactMap { $0["query"].nonEmptyString }
    }

    /// batch32：指定用户关注的问题（公开 API 文档端点
    /// members/{token}/following-questions，include 同文档）。
    static func followedQuestions(token: String) async throws -> [ZhihuFollowedQuestion] {
        let json = try await client.json(
            .get,
            "https://www.zhihu.com/api/v4/members/\(seg(token))/following-questions?offset=0&limit=20",
            include: "data[*].created,answer_count,follower_count,author")
        return json["data"].array.compactMap { item in
            guard let title = item["title"].nonEmptyString else { return nil }
            var q = ZhihuFollowedQuestion()
            q.id = item["id"].string ?? item["id"].int64.map(String.init) ?? ""
            q.title = title
            q.answerCount = item["answer_count"].intValue
            q.followerCount = item["follower_count"].intValue
            return q
        }
    }

    /// batch37：关注/粉丝列表（members/{token}/followees|followers
    /// 网页端点，data[] 为 people 对象）。
    static func contactsURL(_ token: String, followers: Bool) -> String {
        "https://www.zhihu.com/api/v4/members/\(seg(token))/\(followers ? "followers" : "followees")?offset=0&limit=20"
    }

    /// batch37：发私信（POST /api/v4/messages，receiver_hash
    /// 为对方用户 id，网页端同形；失败由 client 抛错透传）。
    static func sendDirectMessage(receiverID: String, text: String) async throws {
        _ = try await client.json(
            .post, "https://www.zhihu.com/api/v4/messages",
            json: ["type": "text", "content": text,
                   "receiver_hash": receiverID])
    }

    // MARK: 互动

    /// 赞同 / 取消赞同，返回最新赞同数。
    static func vote(kind: ZhihuContentKind, id: String, state: ZhihuVoteState) async throws -> Int? {
        let json: ZhihuJSONValue
        switch kind {
        case .answer:
            let type: String
            switch state {
            case .up: type = "up"
            case .down: type = "down"
            case .neutral: type = "neutral"
            }
            json = try await client.json(.post, "https://www.zhihu.com/api/v4/answers/\(seg(id))/voters", json: ["type": type])
        case .article:
            json = try await client.json(.post, "https://www.zhihu.com/api/v4/articles/\(seg(id))/voters", json: ["voting": state == .up ? 1 : 0])
        default:
            // batch11：不支持的 kind 抛错，不再 return nil 假成功
            // （旧行为统一层会以为赞同已生效）。
            throw ZhihuHTTPError(message: "该内容形态暂不支持赞同")
        }
        return json["voteup_count"].int
    }

    static func followQuestion(_ id: String, follow: Bool) async throws {
        _ = try await client.json(follow ? .post : .delete, "https://www.zhihu.com/api/v4/questions/\(seg(id))/followers")
    }

    static func followMember(_ token: String, follow: Bool) async throws {
        _ = try await client.json(follow ? .post : .delete, "https://www.zhihu.com/api/v4/members/\(seg(token))/followers")
    }

    // MARK: 收藏（地址与请求方式同 Android 版 ArticleViewModel）

    static func favoriteFolders(kind: ZhihuContentKind, id: String) async throws -> [ZhihuFavoriteFolderRecord] {
        let json = try await client.json(.get, "https://api.zhihu.com/collections/contents/\(kind.rawValue)/\(seg(id))?limit=50")
        return json["data"].array.compactMap(ZhihuFavoriteFolderRecord.init(json:))
    }

    static func setFavorite(kind: ZhihuContentKind, id: String, folderID: String, add: Bool) async throws {
        _ = try await client.json(
            .put,
            "https://api.zhihu.com/collections/contents/\(kind.rawValue)/\(seg(id))",
            form: [add ? "add_collections" : "remove_collections": folderID]
        )
    }

    // createFavoriteFolder 不迁：新建收藏夹属发布类（batch3 定案，只切换已有夹）。

    static func likeComment(_ id: String, like: Bool) async throws {
        _ = try await client.json(like ? .post : .delete, "https://www.zhihu.com/api/v4/comments/\(seg(id))/like")
    }
    // postComment 不迁：发评论/回复属发布（评论只读+点赞）。日报 dailyStories 不迁：不在 batch3 接口面。

    // MARK: batch14 独有功能（旧仓原文逐个核对后迁入）

    /// 在线浏览历史列表（旧 ReadingHistory.OnlineHistoryEntry.listURL，
    /// 同 Android OnlineHistoryViewModel）。账号接口，调用方先验登录。
    static let onlineHistoryURL =
        "https://api.zhihu.com/unify-consumption/read_history?offset=0&limit=20"

    /// 删除一条在线历史（旧 OnlineHistoryEntry.delete 原样；
    /// 用户点击触发的单发写操作，不做批量/清空自动化）。
    static func deleteOnlineHistory(contentToken: String, contentType: String) async throws {
        _ = try await client.json(
            .post,
            "https://api.zhihu.com/read_history/batch_del",
            json: ["pairs": [["content_token": contentToken,
                               "content_type": contentType]],
                   "clear": false])
    }

    /// 某人的收藏夹列表（旧 PeopleViews.CollectionsView；
    /// token/id 一律 seg 编码，旧写法直拼已修）。
    static func collectionsURL(profileKey: String) -> String {
        "https://www.zhihu.com/api/v4/people/\(seg(profileKey))/collections?limit=20"
    }

    /// 收藏夹内内容（旧 PeopleViews.CollectionItemsView）。
    static func collectionItemsURL(collectionID: String) -> String {
        "https://www.zhihu.com/api/v4/collections/\(seg(collectionID))/items?offset=0&limit=20"
    }

    /// 视频播放地址解析（旧 Components/VideoPlayback
    /// highestQualityURL 原样：play_info + 最高码率 mp4）。
    /// 修：videoID 进 query 前 percentEncode（旧直拼）；
    /// 结果只接受 http/https，解析不到抛错不假成功。
    static func videoPlaybackURL(
        videoID: String, contentID: String, contentType: String
    ) async throws -> URL {
        let json = try await client.json(
            .post,
            "https://www.zhihu.com/api/v4/video/play_info?r=\(ZhihuClient.percentEncode(videoID))",
            json: [
                "content_id": contentID,
                "content_type_str": contentType,
                "video_id": videoID,
                "scene_code": "answer_detail_web",
                "is_only_video": true,
            ],
            headers: ["x-app-za": "OS=webplayer", "x-referer": ""])
        let best = json["video_play"]["playlist"]["mp4"].array
            .max { $0["bitrate"].intValue < $1["bitrate"].intValue }
        guard let string = best?["url"].array.first?.nonEmptyString,
              let url = URL(string: string),
              url.scheme == "https" || url.scheme == "http" else {
            throw ZhihuHTTPError(message: "没有找到可播放的视频地址")
        }
        return url
    }
}
