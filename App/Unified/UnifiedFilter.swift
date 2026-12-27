import Foundation
import SwiftUI

// 筛选类唯一实现：内容过滤/屏蔽一套规则与存储键，四平台共用。
// 对照 Swift/App/UnifiedFilter.swift。
// batch48（反馈3/4/5/7）：屏蔽语义统一——个人主页屏蔽人、
// 详情页屏蔽该条信息、话题卡屏蔽话题；记录带快照
// （昵称/头像/标题/时间）供「我的屏蔽」查看取消，旧版
// 只存「平台:ID」的记录迁移显示不丢；屏蔽变更发通知，
// 信息流立即移除匹配帖不等刷新。

struct BlockedAuthorRecord: Codable, Sendable, Equatable, Identifiable {
    var platform: UnifiedPlatform
    var authorID: String
    var name: String = ""
    var avatarURL: URL? = nil
    var blockedAt: Date? = nil
    /// batch59（反馈8）：作者快照补充（可选字段兼容
    /// 旧存档），供贴吧/X 取消屏蔽同步与列表展示。
    var handle: String? = nil
    var portrait: String? = nil
    var key: String { "\(platform.rawValue):\(authorID)" }
    var id: String { key }
}

struct BlockedPostRecord: Codable, Sendable, Equatable, Identifiable {
    var platform: UnifiedPlatform
    var postID: String
    var title: String = ""
    var authorName: String = ""
    var blockedAt: Date? = nil
    var key: String { "\(platform.rawValue):\(postID)" }
    var id: String { key }
}

struct BlockedTopicRecord: Codable, Sendable, Equatable, Identifiable {
    var platform: UnifiedPlatform
    var name: String
    var blockedAt: Date? = nil
    var key: String { "\(platform.rawValue):\(name)" }
    var id: String { key }
}

struct UnifiedFilterRules: Codable, Sendable, Equatable {
    var blockedKeywords: [String] = []
    var blockedAuthorIDs: [String] = []   // "平台:作者ID"
    /// batch33 补充：屏蔽的话题/吧/问题（"平台:名称"）。
    var blockedTopics: [String] = []
    /// batch48（反馈7）：屏蔽的单条信息（"平台:帖ID"）。
    var blockedPostIDs: [String] = []
    /// batch48（反馈4）：屏蔽记录快照（昵称/头像/标题/时间）。
    var blockedAuthorRecords: [BlockedAuthorRecord] = []
    var blockedPostRecords: [BlockedPostRecord] = []
    var blockedTopicRecords: [BlockedTopicRecord] = []
    var hideSensitiveMedia: Bool = true
    var enabledSearchPlatforms: [UnifiedPlatform] = [.weibo, .tieba, .zhihu]

    init() {}
    // 旧存档缺新字段时逐项兜底，不整表解码失败丢屏蔽名单。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        blockedKeywords = try c.decodeIfPresent(
            [String].self, forKey: .blockedKeywords) ?? []
        blockedAuthorIDs = try c.decodeIfPresent(
            [String].self, forKey: .blockedAuthorIDs) ?? []
        blockedTopics = try c.decodeIfPresent(
            [String].self, forKey: .blockedTopics) ?? []
        blockedPostIDs = try c.decodeIfPresent(
            [String].self, forKey: .blockedPostIDs) ?? []
        blockedAuthorRecords = try c.decodeIfPresent(
            [BlockedAuthorRecord].self,
            forKey: .blockedAuthorRecords) ?? []
        blockedPostRecords = try c.decodeIfPresent(
            [BlockedPostRecord].self,
            forKey: .blockedPostRecords) ?? []
        blockedTopicRecords = try c.decodeIfPresent(
            [BlockedTopicRecord].self,
            forKey: .blockedTopicRecords) ?? []
        hideSensitiveMedia = try c.decodeIfPresent(
            Bool.self, forKey: .hideSensitiveMedia) ?? true
        enabledSearchPlatforms = try c.decodeIfPresent(
            [UnifiedPlatform].self, forKey: .enabledSearchPlatforms)
            ?? [.weibo, .tieba, .zhihu]
    }

    func allows(_ post: UnifiedPost) -> Bool {
        if blockedPostIDs.contains(post.id.key) {
            return false
        }
        if blockedAuthorIDs.contains("\(post.id.platform.rawValue):\(post.author.id)") {
            return false
        }
        if post.topics.contains(where: {
            // batch59 补充12：话题名归一化后比对
            // （带 # 旧记录与裸名同话题）。
            blockedTopics.contains(
                "\(post.id.platform.rawValue):\(UnifiedLocalTopicStore.normalizedName(post.id.platform, $0.name))")
                || blockedTopics.contains(
                    "\(post.id.platform.rawValue):\($0.name)")
        }) {
            return false
        }
        // batch48（反馈7）：屏蔽词四平台生效，标题/正文/
        // 文章标题摘要/正文块/话题名都查。
        var parts = [post.title ?? "", post.body.plainText]
        if let article = post.article {
            parts.append(article.title ?? "")
            parts.append(article.summary ?? "")
        }
        if let blocks = post.bodyBlocks {
            parts += blocks.compactMap(\.text)
        }
        parts += post.topics.map(\.name)
        let text = parts.joined(separator: "\n")
        return !blockedKeywords.contains { !$0.isEmpty && text.contains($0) }
    }

    func apply(to posts: [UnifiedPost]) -> [UnifiedPost] {
        posts.filter(allows)
    }

    /// 旧 ID 记录迁移：有 ID 无快照的补一条占位记录
    /// （显示平台+ID），不丢旧屏蔽。
    mutating func migrateLegacyRecords() {
        for key in blockedAuthorIDs
        where !blockedAuthorRecords.contains(where: { $0.key == key }) {
            let parts = key.split(separator: ":", maxSplits: 1)
                .map(String.init)
            guard parts.count == 2,
                  let platform = UnifiedPlatform(rawValue: parts[0])
            else { continue }
            blockedAuthorRecords.append(BlockedAuthorRecord(
                platform: platform, authorID: parts[1]))
        }
        for key in blockedPostIDs
        where !blockedPostRecords.contains(where: { $0.key == key }) {
            let parts = key.split(separator: ":", maxSplits: 1)
                .map(String.init)
            guard parts.count == 2,
                  let platform = UnifiedPlatform(rawValue: parts[0])
            else { continue }
            blockedPostRecords.append(BlockedPostRecord(
                platform: platform, postID: parts[1]))
        }
        for key in blockedTopics
        where !blockedTopicRecords.contains(where: { $0.key == key }) {
            let parts = key.split(separator: ":", maxSplits: 1)
                .map(String.init)
            guard parts.count == 2,
                  let platform = UnifiedPlatform(rawValue: parts[0])
            else { continue }
            blockedTopicRecords.append(BlockedTopicRecord(
                platform: platform, name: parts[1]))
        }
    }
}

extension Notification.Name {
    /// batch48（反馈5）：屏蔽规则变更，信息流立即过滤。
    static let unifiedFilterChanged =
        Notification.Name("swifth.unifiedFilterChanged")
    /// batch59（反馈8）：屏蔽账号同步失败（本地已生效），
    /// userInfo["message"] 为提示文案，我的屏蔽页呈现。
    static let unifiedBlockSyncFailed =
        Notification.Name("swifth.unifiedBlockSyncFailed")
}

enum UnifiedFilterStore {
    private static let key = "swifth.unifiedFilterRules"
    static func load() -> UnifiedFilterRules {
        guard let data = UserDefaults.standard.data(forKey: key),
              var rules = try? JSONDecoder().decode(UnifiedFilterRules.self, from: data)
        else { return UnifiedFilterRules() }
        rules.migrateLegacyRecords()
        return rules
    }
    static func save(_ rules: UnifiedFilterRules) {
        if let data = try? JSONEncoder().encode(rules) {
            UserDefaults.standard.set(data, forKey: key)
        }
        NotificationCenter.default.post(
            name: .unifiedFilterChanged, object: nil)
    }

    // MARK: batch48 屏蔽三类统一入口（人/信息/话题）

    static func isAuthorBlocked(
        _ platform: UnifiedPlatform, authorID: String
    ) -> Bool {
        load().blockedAuthorIDs.contains(
            "\(platform.rawValue):\(authorID)")
    }

    static func isPostBlocked(_ post: UnifiedPost) -> Bool {
        load().blockedPostIDs.contains(post.id.key)
    }

    static func isTopicBlocked(
        _ platform: UnifiedPlatform, name: String
    ) -> Bool {
        let normalized = UnifiedLocalTopicStore
            .normalizedName(platform, name)
        let topics = load().blockedTopics
        return topics.contains("\(platform.rawValue):\(normalized)")
            || topics.contains("\(platform.rawValue):\(name)")
    }

    /// 屏蔽/取消屏蔽人（个人主页语义），存昵称头像快照。
    static func setAuthorBlocked(
        _ platform: UnifiedPlatform, author: UnifiedAuthor,
        blocked: Bool
    ) {
        var rules = load()
        let key = "\(platform.rawValue):\(author.id)"
        if blocked {
            if !rules.blockedAuthorIDs.contains(key) {
                rules.blockedAuthorIDs.append(key)
            }
            rules.blockedAuthorRecords.removeAll { $0.key == key }
            rules.blockedAuthorRecords.append(BlockedAuthorRecord(
                platform: platform, authorID: author.id,
                name: author.name, avatarURL: author.avatarURL,
                blockedAt: Date(),
                handle: author.handle, portrait: author.portrait))
        } else {
            rules.blockedAuthorIDs.removeAll { $0 == key }
            rules.blockedAuthorRecords.removeAll { $0.key == key }
        }
        save(rules)
        syncAuthorBlockedToAccount(
            platform, author: author, blocked: blocked)
    }

    /// batch59（反馈8）：屏蔽同步集中触发——本地记录
    /// 先保存、信息流立即过滤；屏蔽同步开时异步调
    /// 平台真接口（微博/X 拉黑、贴吧防御式拉黑、
    /// 知乎走已有本地名单实现），取消屏蔽同理反映
    /// 账号。失败发通知如实提示，本地屏蔽不回滚。
    /// routeOwner 此处不可得传空（当前账号）；X 多
    /// 账号场景可能失败并提示。真接口只对屏蔽人，
    /// 屏蔽信息/话题恒本地不走这里。
    private static func syncAuthorBlockedToAccount(
        _ platform: UnifiedPlatform, author: UnifiedAuthor,
        blocked: Bool
    ) {
        guard UnifiedSyncSettings.blockToAccount,
              platform != .rss, !author.id.isEmpty else { return }
        Task {
            do {
                try await UnifiedProviderRegistry
                    .provider(for: platform)
                    .setAuthorBlocked(
                        author, routeOwner: "", blocked: blocked)
            } catch {
                if UnifiedErrorMessage.isCancellation(error) {
                    return
                }
                let message = "本地已\(blocked ? "屏蔽" : "取消屏蔽")"
                    + "「\(author.name.isEmpty ? author.id : author.name)」"
                    + "，但\(platform.rawValue)账号同步失败："
                    + UnifiedErrorMessage.text(
                        for: error, platform: platform)
                await MainActor.run {
                    NotificationCenter.default.post(
                        name: .unifiedBlockSyncFailed,
                        object: nil,
                        userInfo: ["message": message])
                }
            }
        }
    }

    /// 屏蔽/取消屏蔽单条信息（详情页语义），存标题快照。
    static func setPostBlocked(_ post: UnifiedPost, blocked: Bool) {
        var rules = load()
        let key = post.id.key
        if blocked {
            if !rules.blockedPostIDs.contains(key) {
                rules.blockedPostIDs.append(key)
            }
            let title = post.title
                ?? post.article?.title
                ?? String(post.body.plainText.prefix(80))
            rules.blockedPostRecords.removeAll { $0.key == key }
            rules.blockedPostRecords.append(BlockedPostRecord(
                platform: post.id.platform, postID: post.id.rawID,
                title: title, authorName: post.author.name,
                blockedAt: Date()))
        } else {
            rules.blockedPostIDs.removeAll { $0 == key }
            rules.blockedPostRecords.removeAll { $0.key == key }
        }
        save(rules)
    }

    /// 屏蔽/取消屏蔽话题（话题卡/话题页语义）。
    static func setTopicBlocked(
        _ platform: UnifiedPlatform, name: String, blocked: Bool
    ) {
        var rules = load()
        // batch59 补充12：存归一化裸名，取消时带 #
        // 旧键一并清。
        let normalized = UnifiedLocalTopicStore
            .normalizedName(platform, name)
        let key = "\(platform.rawValue):\(normalized)"
        let legacyKey = "\(platform.rawValue):\(name)"
        if blocked {
            if !rules.blockedTopics.contains(key) {
                rules.blockedTopics.append(key)
            }
            rules.blockedTopicRecords.removeAll {
                $0.key == key || $0.key == legacyKey
            }
            rules.blockedTopicRecords.append(BlockedTopicRecord(
                platform: platform, name: normalized,
                blockedAt: Date()))
        } else {
            rules.blockedTopics.removeAll {
                $0 == key || $0 == legacyKey
            }
            rules.blockedTopicRecords.removeAll {
                $0.key == key || $0.key == legacyKey
            }
        }
        save(rules)
    }
}

/// batch33 补充 + batch36（阶段2补充1）：喜欢/关注/收藏/
/// 评论/浏览/屏蔽同步账号还是留本地。琦琦定默认留本地：
/// 键升 v2 全默认关（旧键默认开的历史值不沿用），
/// 用户在账号与数据页主动开才同步。关=只存本机不发
/// 平台写请求；平台无同步接口的本就本地，如实标注。
enum UnifiedSyncSettings {
    static let likeKey = "sync.v2.likeToAccount"
    static let followKey = "sync.v2.followToAccount"
    static let collectKey = "sync.v2.collectToAccount"
    // batch59（反馈9/10）：评论同步、浏览记录同步已
    // 去掉——本应用不支持发评论，浏览记录只存本机。
    static let blockKey = "sync.v2.blockToAccount"

    private static func flag(_ key: String) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? false
    }
    static var likeToAccount: Bool { flag(likeKey) }
    static var followToAccount: Bool { flag(followKey) }
    static var collectToAccount: Bool { flag(collectKey) }
    static var blockToAccount: Bool { flag(blockKey) }
}

/// batch48（反馈3/4/7）：「我的屏蔽」页——从设置挪到
/// 我的页我的收藏下面。分四区：屏蔽的人/屏蔽的信息/
/// 屏蔽的话题/屏蔽词，均可查看取消；屏蔽词四平台
/// 生效。知乎旧屏蔽词/屏蔽用户（ZhihuAppSettings）
/// 首次打开合并进来不丢，增删同步回知乎存储保持
/// 知乎 Core 过滤口径一致。
struct UnifiedMyBlocksPage: View {
    @State private var rules = UnifiedFilterStore.load()
    @State private var newKeyword = ""
    @State private var importedZhihu = false
    /// batch59（反馈8）：平台屏蔽列表状态（同步开时拉，
    /// 拉不到逐平台如实标注）与同步失败提示。
    @State private var platformBlockNotes: [UnifiedPlatform: String] = [:]
    @State private var platformBlockedAuthors:
        [UnifiedPlatform: [UnifiedAuthor]] = [:]
    @State private var syncFailureMessage: String?
    @AppStorage(UnifiedSyncSettings.blockKey)
    private var syncBlock = false

    var body: some View {
        List {
            Section {
                if rules.blockedAuthorRecords.isEmpty {
                    Text("在个人主页可屏蔽该作者")
                        .foregroundStyle(.secondary)
                }
                ForEach(sortedAuthors) { record in
                    HStack(spacing: 10) {
                        UnifiedAvatarView(
                            author: UnifiedAuthor(
                                id: record.authorID,
                                name: record.name.isEmpty
                                    ? record.authorID : record.name,
                                avatarURL: record.avatarURL),
                            size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(record.name.isEmpty
                                 ? record.authorID : record.name)
                                .lineLimit(1)
                            Text(subtitle(
                                platform: record.platform,
                                date: record.blockedAt,
                                extra: record.name.isEmpty
                                    ? "旧记录" : nil))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        // batch59 补充11：取消屏蔽同统一
                        // 屏蔽圆钮（已屏蔽态）。
                        UnifiedBlockButton(
                            blocked: true, kind: .author,
                            accessibilityLabel: "取消屏蔽") {
                            unblockAuthor(record)
                        }
                    }
                }
                .onDelete { offsets in
                    for index in offsets {
                        unblockAuthor(sortedAuthors[index])
                    }
                }
            } header: {
                Text("屏蔽的人")
            } footer: {
                Text("个人主页屏蔽的是人，该作者所有信息都不再出现。")
            }
            Section {
                if rules.blockedPostRecords.isEmpty {
                    Text("在信息详情页可屏蔽该条信息")
                        .foregroundStyle(.secondary)
                }
                ForEach(sortedPosts) { record in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(record.title.isEmpty
                                 ? record.postID : record.title)
                                .lineLimit(2)
                            Text(subtitle(
                                platform: record.platform,
                                date: record.blockedAt,
                                extra: record.authorName.isEmpty
                                    ? nil : record.authorName))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        UnifiedBlockButton(
                            blocked: true, kind: .post,
                            accessibilityLabel: "取消屏蔽") {
                            UnifiedFilterStore.setPostBlocked(
                                placeholderPost(record),
                                blocked: false)
                            reload()
                        }
                    }
                }
                .onDelete { offsets in
                    for index in offsets {
                        UnifiedFilterStore.setPostBlocked(
                            placeholderPost(sortedPosts[index]),
                            blocked: false)
                    }
                    reload()
                }
            } header: {
                Text("屏蔽的信息")
            } footer: {
                Text("信息详情页屏蔽的是该条信息，作者其他信息不受影响。")
            }
            Section {
                if rules.blockedTopicRecords.isEmpty {
                    Text("在话题卡或话题页可屏蔽该话题")
                        .foregroundStyle(.secondary)
                }
                ForEach(sortedTopics) { record in
                    HStack(spacing: 10) {
                        Image(systemName: "number")
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(record.name).lineLimit(1)
                            Text(subtitle(
                                platform: record.platform,
                                date: record.blockedAt, extra: nil))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        UnifiedBlockButton(
                            blocked: true, kind: .topic,
                            accessibilityLabel: "取消屏蔽") {
                            UnifiedFilterStore.setTopicBlocked(
                                record.platform, name: record.name,
                                blocked: false)
                            reload()
                        }
                    }
                }
                .onDelete { offsets in
                    for index in offsets {
                        let record = sortedTopics[index]
                        UnifiedFilterStore.setTopicBlocked(
                            record.platform, name: record.name,
                            blocked: false)
                    }
                    reload()
                }
            } header: {
                Text("屏蔽的话题")
            } footer: {
                Text("话题卡或话题页屏蔽的是该话题/吧/问题/标签。")
            }
            Section {
                HStack {
                    TextField("添加屏蔽词", text: $newKeyword)
                        .onSubmit { addKeyword() }
                    Button("添加") { addKeyword() }
                        .disabled(newKeyword
                            .trimmingCharacters(in: .whitespaces)
                            .isEmpty)
                }
                ForEach(rules.blockedKeywords, id: \.self) { keyword in
                    Text(keyword)
                }
                .onDelete { offsets in
                    let removed = offsets.map {
                        rules.blockedKeywords[$0]
                    }
                    var next = UnifiedFilterStore.load()
                    next.blockedKeywords.removeAll {
                        removed.contains($0)
                    }
                    UnifiedFilterStore.save(next)
                    Task {
                        for keyword in removed {
                            await ZhihuProvider()
                                .removeBlockedKeyword(keyword)
                        }
                    }
                    reload()
                }
            } header: {
                Text("屏蔽词")
            } footer: {
                Text("标题或正文包含屏蔽词的内容将不会出现在信息流中，四平台都生效。")
            }
            Section {
                if !syncBlock {
                    Text("屏蔽同步未开启：屏蔽只存本机，不读取平台屏蔽列表。")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(UnifiedPlatform.socialCases, id: \.self) {
                        platform in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(platform.rawValue)
                            Text(platformBlockNotes[platform]
                                 ?? "正在读取…")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        ForEach(
                            platformBlockedAuthors[platform] ?? [],
                            id: \.id
                        ) { author in
                            HStack(spacing: 10) {
                                UnifiedAvatarView(
                                    author: author, size: 32)
                                Text(author.name.isEmpty
                                     ? author.id : author.name)
                                    .lineLimit(1)
                                Spacer()
                                UnifiedBlockButton(
                                    blocked: true, kind: .author,
                                    accessibilityLabel: "取消屏蔽") {
                                    UnifiedFilterStore
                                        .setAuthorBlocked(
                                            platform,
                                            author: author,
                                            blocked: false)
                                    platformBlockedAuthors[platform]?
                                        .removeAll {
                                            $0.id == author.id
                                        }
                                    reload()
                                }
                            }
                        }
                    }
                }
            } header: {
                Text("平台屏蔽列表")
            } footer: {
                Text("屏蔽同步开启时，屏蔽/取消屏蔽人会同步到账号（微博/X 拉黑真接口；贴吧拉黑接口未确认，失败会提示；知乎屏蔽存本机名单）。屏蔽信息与话题恒本地。")
            }
        }
        .navigationTitle("我的屏蔽")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
        .task {
            await importZhihuBlocklist()
            await loadPlatformBlocklists()
        }
        .onAppear { reload() }
        .onReceive(NotificationCenter.default.publisher(
            for: .unifiedBlockSyncFailed)) { note in
            syncFailureMessage =
                note.userInfo?["message"] as? String
        }
        .alert("屏蔽同步提示", isPresented: Binding(
            get: { syncFailureMessage != nil },
            set: { if !$0 { syncFailureMessage = nil } })) {
            Button("好", role: .cancel) {
                syncFailureMessage = nil
            }
        } message: {
            Text(syncFailureMessage ?? "")
        }
    }

    private var sortedAuthors: [BlockedAuthorRecord] {
        rules.blockedAuthorRecords.sorted {
            ($0.blockedAt ?? .distantPast)
                > ($1.blockedAt ?? .distantPast)
        }
    }
    private var sortedPosts: [BlockedPostRecord] {
        rules.blockedPostRecords.sorted {
            ($0.blockedAt ?? .distantPast)
                > ($1.blockedAt ?? .distantPast)
        }
    }
    private var sortedTopics: [BlockedTopicRecord] {
        rules.blockedTopicRecords.sorted {
            ($0.blockedAt ?? .distantPast)
                > ($1.blockedAt ?? .distantPast)
        }
    }

    private func subtitle(
        platform: UnifiedPlatform, date: Date?, extra: String?
    ) -> String {
        var parts = [platform.rawValue]
        if let extra, !extra.isEmpty { parts.append(extra) }
        if let date {
            parts.append(date.formatted(
                date: .abbreviated, time: .shortened))
        }
        return parts.joined(separator: " · ")
    }

    private func placeholderPost(
        _ record: BlockedPostRecord
    ) -> UnifiedPost {
        UnifiedPost(
            id: UnifiedPostID(
                platform: record.platform, rawID: record.postID),
            author: UnifiedAuthor(name: record.authorName),
            title: record.title, body: RichText(plain: ""))
    }

    private func reload() {
        rules = UnifiedFilterStore.load()
    }

    private func unblockAuthor(_ record: BlockedAuthorRecord) {
        // batch59（反馈8）：取消屏蔽走集中同步（同步开
        // 时反映账号，失败弹提示），带上作者快照。
        UnifiedFilterStore.setAuthorBlocked(
            record.platform,
            author: UnifiedAuthor(
                id: record.authorID, name: record.name,
                handle: record.handle,
                avatarURL: record.avatarURL,
                portrait: record.portrait),
            blocked: false)
        reload()
    }

    /// batch59（反馈8）：拉四平台屏蔽列表，拉不到逐
    /// 平台如实标注不编造。知乎无账号屏蔽列表接口，
    /// 只标注本机名单口径。
    private func loadPlatformBlocklists() async {
        guard syncBlock else { return }
        for platform in UnifiedPlatform.socialCases {
            if platform == .zhihu {
                let count = await ZhihuProvider()
                    .blocklist().users.count
                platformBlockNotes[platform] =
                    "知乎屏蔽存本机名单（现有实现不发账号请求），本机名单 \(count) 人"
                continue
            }
            do {
                let page = try await UnifiedProviderRegistry
                    .provider(for: platform)
                    .blockedAuthorsPage(cursor: nil)
                platformBlockedAuthors[platform] = page.authors
                platformBlockNotes[platform] = page.authors.isEmpty
                    ? "平台屏蔽列表为空"
                    : "平台已拉黑 \(page.authors.count) 人"
                        + (page.nextCursor == nil
                           ? "" : "（仅第一页）")
            } catch {
                platformBlockNotes[platform] =
                    "平台屏蔽列表拉不到："
                    + UnifiedErrorMessage.text(
                        for: error, platform: platform)
            }
        }
    }

    private func addKeyword() {
        let keyword = newKeyword
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return }
        var next = UnifiedFilterStore.load()
        if !next.blockedKeywords.contains(keyword) {
            next.blockedKeywords.append(keyword)
            UnifiedFilterStore.save(next)
        }
        newKeyword = ""
        Task {
            try? await ZhihuProvider()
                .addBlockedKeyword(keyword)
        }
        reload()
    }

    /// 知乎旧屏蔽词/用户合并进统一记录（只合并不删
    /// 知乎存储，知乎 Core 过滤继续生效）。
    private func importZhihuBlocklist() async {
        guard !importedZhihu else { return }
        importedZhihu = true
        let list = await ZhihuProvider().blocklist()
        var next = UnifiedFilterStore.load()
        var changed = false
        for keyword in list.keywords
        where !next.blockedKeywords.contains(keyword) {
            next.blockedKeywords.append(keyword)
            changed = true
        }
        for user in list.users {
            let key = "\(UnifiedPlatform.zhihu.rawValue):\(user.id)"
            if !next.blockedAuthorIDs.contains(key) {
                next.blockedAuthorIDs.append(key)
                changed = true
            }
            if !next.blockedAuthorRecords.contains(
                where: { $0.key == key }) {
                next.blockedAuthorRecords.append(
                    BlockedAuthorRecord(
                        platform: .zhihu, authorID: user.id,
                        name: user.name))
                changed = true
            }
        }
        if changed {
            UnifiedFilterStore.save(next)
            reload()
        }
    }
}
