import Foundation

// 贴吧 Live 映射层（batch14 路A）：TiebaPure 内部模型 -> 模块边界
// 模型、内部错误 -> TiebaError 的唯一落点。内部类型（Account /
// ThreadSummary / Post / ContentBlock 等）不出 TiebaModule，App 层
// 只认 TiebaModels 的边界类型。无发布/签到/消息映射（已砍，不迁）。
// 未编译（本机无 Swift 工具链），见 batch14/tieba-live/NOTES.md。

enum TiebaLiveMapping {

    // MARK: - 账号 / 作者 / 吧

    static func accountSummary(_ account: Account) -> TiebaAccountSummary {
        let displayName = account.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = account.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return TiebaAccountSummary(
            id: Int64(account.uid),
            name: displayName.isEmpty ? (name.isEmpty ? nil : name) : displayName,
            portrait: account.portrait.isEmpty ? nil : account.portrait,
            avatarURL: account.portraitURL,
            detail: nil
        )
    }

    static func author(_ user: UserSummary) -> TiebaAuthorSummary {
        TiebaAuthorSummary(
            id: user.id,
            name: user.displayNameResolved,
            portrait: user.portrait.isEmpty ? nil : user.portrait,
            avatarURL: user.portraitURL,
            // 内部 UserSummary 无认证标记字段，不编造，恒 false。
            isVerified: false
        )
    }

    static func forum(_ forum: Forum) -> TiebaForumSummary {
        TiebaForumSummary(
            id: forum.id,
            name: forum.displayName.isEmpty ? forum.name : forum.displayName,
            avatarURL: forum.avatarURL,
            // followedForums 路径 ForumMapper 填 0 表示未知，映射为 nil
            // 而非把 0 当真实计数展示。
            memberCount: forum.memberCount > 0 ? forum.memberCount : nil,
            threadCount: forum.threadCount > 0 ? forum.threadCount : nil,
            // 等级/签到状态内部 Forum 无字段（签到功能已砍），留空/false，
            // UI 不得据此断言「未签到」，见 NOTES.md 风险登记。
            levelName: "",
            isSigned: false
        )
    }

    // MARK: - 帖子

    static func threadSummary(_ thread: ThreadSummary, isCollected: Bool = false) -> TiebaThreadSummary {
        TiebaThreadSummary(
            id: thread.id,
            firstPostID: thread.firstPostID.flatMap { Int64(exactly: $0) },
            forumID: thread.forumID,
            forumName: nonEmpty(thread.forumName),
            // run47 第12项：吧卡头像/成员数/帖子数透传，内部
            // ThreadSummary 已由 ThreadMapper 从 forumInfo 解析，
            // 旧映射不传导致 feed 阶段恒 nil、卡片只有吧名。
            forumAvatarURL: thread.forumAvatarURL,
            forumMemberCount: thread.forumMemberCount,
            forumThreadCount: thread.forumThreadCount,
            title: nonEmpty(thread.title),
            excerpt: thread.textPreview.trimmingCharacters(in: .whitespacesAndNewlines),
            author: author(thread.author),
            createdAt: thread.createdAt,
            replyCount: thread.replyCount,
            viewCount: thread.viewCount,
            likeCount: thread.likeCount,
            isLiked: thread.isLiked,
            isCollected: isCollected,
            imageURLs: imageURLs(from: thread.blocks),
            images: images(from: thread.blocks),
            isPinned: thread.isTop,
            isFeatured: thread.isGood
        )
    }

    static func threadSummary(_ result: SearchResult) -> TiebaThreadSummary {
        TiebaThreadSummary(
            id: result.threadID,
            // 搜索命中的是回复楼时 postID 是回复 id，不是主楼 id；
            // 当 firstPostID 用会让点赞/收藏标记错楼，只在主题命中时带入。
            firstPostID: result.isReplyMatch
                ? nil
                : result.postID.flatMap { Int64(exactly: $0) },
            forumID: result.forumID,
            forumName: nonEmpty(result.forumName),
            // 搜索 forum_info 只有 forum_name/avatar，无成员/
            // 帖子数，两计数如实 nil 不编造（见 SearchResult）。
            forumAvatarURL: result.forumAvatarURL,
            forumMemberCount: result.forumMemberCount,
            forumThreadCount: result.forumThreadCount,
            title: nonEmpty(result.title),
            excerpt: result.content.trimmingCharacters(in: .whitespacesAndNewlines),
            author: author(result.author),
            createdAt: result.createdAt,
            replyCount: result.replyCount,
            // 搜索接口无浏览数，内部 threadSummary 填 0 是占位；
            // 边界层如实给 nil，不把占位当真实 0 展示。
            viewCount: nil,
            likeCount: result.likeCount,
            isLiked: false,
            isCollected: false,
            imageURLs: imageURLs(from: result.blocks),
            images: images(from: result.blocks),
            isPinned: false,
            isFeatured: false
        )
    }

    static func post(_ post: Post) -> TiebaPost {
        var result = TiebaPost(
            id: Int64(exactly: post.id) ?? 0,
            threadID: post.threadID,
            floor: post.floor > 0 ? post.floor : nil,
            author: author(post.author),
            blocks: blocks(post.blocks),
            createdAt: post.createdAt,
            likeCount: post.likeCount,
            isLiked: post.isLiked,
            subposts: post.previewSubposts.map { subpost($0, threadID: post.threadID) }
        )
        result.subpostCount = post.subpostCount
        return result
    }

    static func subpost(_ subpost: Subpost, threadID: Int64) -> TiebaPost {
        TiebaPost(
            id: Int64(exactly: subpost.id) ?? 0,
            threadID: threadID,
            floor: subpost.floor > 0 ? subpost.floor : nil,
            author: author(subpost.author),
            blocks: blocks(subpost.blocks),
            createdAt: subpost.createdAt,
            likeCount: subpost.likeCount,
            isLiked: subpost.isLiked,
            subposts: []
        )
    }

    // MARK: - 内容块

    /// 内部 ContentBlock -> 边界 TiebaContentBlock。降级规则（登记）：
    /// mention 无边界对应，降为纯文本（丢 userID 跳转）；voice 无边界
    /// 对应，降为「[语音]」文本占位（md5 不出模块，播放不迁）；
    /// 无可播 URL 的 video 丢弃（封面不冒充图片）；空文本丢弃。
    static func blocks(_ blocks: [ContentBlock]) -> [TiebaContentBlock] {
        blocks.compactMap { block in
            switch block {
            case .text(let text):
                return text.isEmpty ? nil : .text(text)
            case .link(let title, let url):
                let label = title.isEmpty ? (url?.absoluteString ?? "") : title
                return label.isEmpty ? nil : .link(text: label, url: url)
            case .mention(_, let text):
                return text.isEmpty ? nil : .text(text)
            case .emoticon(let code):
                return code.isEmpty ? nil : .emoticon(TiebaEmoticon.displayText(for: code))
            case .image(let image):
                guard let url = image.originalURL ?? image.thumbnailURL else { return nil }
                return .image(
                    url: url,
                    thumbnailURL: image.thumbnailURL,
                    width: image.width > 0 ? image.width : nil,
                    height: image.height > 0 ? image.height : nil
                )
            case .video(let video):
                guard let url = video.videoURL ?? video.webURL else { return nil }
                return .video(
                    url: url,
                    coverURL: video.coverURL,
                    durationSeconds: video.duration > 0 ? video.duration : nil
                )
            case .voice(let voice):
                let seconds = voice.durationMilliseconds / 1_000
                return .text(seconds > 0 ? "[语音 \(seconds)秒]" : "[语音]")
            }
        }
    }

    private static func imageURLs(from blocks: [ContentBlock]) -> [URL] {
        blocks.compactMap { block in
            guard case .image(let image) = block else { return nil }
            return image.originalURL ?? image.thumbnailURL
        }
    }

    /// batch35：图片真宽高+缩略图透传（此前只抽 URL，
    /// 统一层无尺寸按 4:3 裁切，比例错乱根因）。
    private static func images(
        from blocks: [ContentBlock]) -> [TiebaThreadImage] {
        blocks.compactMap { block in
            guard case .image(let image) = block,
                  let url = image.originalURL ?? image.thumbnailURL
            else { return nil }
            return TiebaThreadImage(
                url: url,
                thumbnailURL: image.thumbnailURL,
                width: image.width > 0 ? image.width : nil,
                height: image.height > 0 ? image.height : nil)
        }
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              trimmed.isEmpty == false else { return nil }
        return trimmed
    }

    // MARK: - 错误映射

    /// 内部错误 -> TiebaError 单点映射（D-02）。CancellationError 不在
    /// 此处理，调用方原样上抛；badStatus 的 body Data 绝不进文案/日志。
    static func mapError(_ error: Error) -> TiebaError {
        switch error {
        case let tiebaError as TiebaError:
            return tiebaError
        case let apiError as TiebaAPIError:
            switch apiError {
            case .sessionExpired:
                return .sessionExpired
            case .response(let code, let message):
                return .network(message.isEmpty ? "贴吧请求失败（\(code)）" : message)
            case .emptyResponse, .missingMainPost:
                return .network(apiError.description)
            }
        case let httpError as TiebaHTTPError:
            switch httpError {
            case .badStatus(let code, _):
                // 401 按会话失效处理供 UI 引导重登；403 可能是风控/WAF，
                // 不冒充登录失效，如实报 HTTP 状态。
                return code == 401 ? .sessionExpired : .network("贴吧请求失败（HTTP \(code)）")
            case .invalidURL, .invalidResponse:
                return .network("贴吧响应无效，请稍后重试")
            case .responseTooLarge:
                return .network("贴吧响应过大，已停止加载")
            case .invalidMIMEType:
                return .network("贴吧响应类型无效，请稍后重试")
            }
        case let urlError as URLError:
            return .network(urlError.localizedDescription)
        case let authError as AuthSessionError:
            switch authError {
            case .missingRequiredCookies, .untrustedCookie:
                return .notLoggedIn
            case .disallowedNavigation:
                return .unsupported("登录跳转被拦截，请重新登录")
            }
        case let loginError as LoginValidationError:
            return .network(loginError.description)
        case let storeError as AccountStoreError:
            switch storeError {
            case .invalidCredentials, .sessionChanged:
                return .sessionExpired
            case .cancellationRollbackFailed:
                return .network("登录状态保存失败，请重新登录")
            }
        case let keychainError as KeychainError:
            switch keychainError {
            case .status(let status):
                return .network("账号存储不可用（\(status)），请稍后重试")
            case .invalidItemAttributes:
                return .network("账号存储数据损坏，请重新登录")
            }
        case is AccountMigrationError:
            return .network("账号数据迁移失败，请重新登录")
        case let mutationError as TiebaMutationError:
            // missingTBS 意味着登录校验信息刷不出来，按会话失效引导重登；
            // 其余是参数无效，如实 unsupported 不编造。
            return mutationError == .missingTBS
                ? .sessionExpired
                : .unsupported(mutationError.description)
        case let profileError as UserProfileAPIError:
            switch profileError {
            case .missingTBS:
                return .sessionExpired
            case .missingPortrait, .missingUserIdentifier:
                return .unsupported(profileError.description)
            case .missingProfile:
                return .network(profileError.description)
            }
        case let profileMutationError as UserProfileMutationError:
            switch profileMutationError {
            case .unsupportedByService:
                return .unsupported(profileMutationError.description)
            case .outcomeUnknown:
                // 请求已发出但结果未知：文案必须阻止自动重试。
                return .network(profileMutationError.description)
            case .missingNickname, .invalidForumID, .invalidForumName,
                 .invalidThreadID, .invalidFirstPostID:
                return .unsupported(profileMutationError.description)
            }
        case let favoriteError as AccountThreadFavoriteMutationError:
            return .unsupported(favoriteError.description)
        case let resolutionError as UserNameResolutionError:
            return .unsupported(resolutionError.description)
        case let validationError as TiebaRequestValidationError:
            switch validationError {
            case .invalidPage:
                return .invalidCursor
            case .invalidIdentifier, .invalidLoadType:
                return .unsupported("请求参数无效")
            }
        case is DecodingError:
            return .network("贴吧返回数据无法解析，请稍后重试")
        default:
            #if DEBUG
            return .network("贴吧请求失败，请稍后重试（\(type(of: error))）")
            #else
            return .network("贴吧请求失败，请稍后重试")
            #endif
        }
    }
}
