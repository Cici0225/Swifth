import SwiftUI

// batch24（真机定案9/10）：记笔记 + 离线缓存本地存储。
// 笔记只存本地、不发平台；离线缓存存正文全文+评论+笔记。
// 落点统一层 App/Unified，JSON 原子写 Application Support，
// 不走相册（旧悬浮栏「保存原图」点按闪退且存的东西不对，
// 本批整体替换为离线缓存语义）。

struct UnifiedNoteRecord: Identifiable, Codable, Hashable, Sendable {
    var id: String { postKey }
    var postKey: String
    var platform: UnifiedPlatform
    /// 原文标题（无标题用正文开头），列表上行小浅字。
    var sourceTitle: String
    var markdown: String
    var post: UnifiedPost
    var updatedAt: Date

    /// 列表下行：笔记标题/开头（首个非空行，去 Markdown 标记）。
    var headline: String {
        for line in markdown.split(separator: "\n") {
            let cleaned = line.trimmingCharacters(
                in: CharacterSet(charactersIn: "#>*`- \t"))
            if !cleaned.isEmpty { return cleaned }
        }
        return "（空笔记）"
    }
}

struct UnifiedOfflineRecord: Identifiable, Codable, Hashable, Sendable {
    var id: String { postKey }
    var postKey: String
    var post: UnifiedPost
    var comments: [UnifiedComment]
    var noteMarkdown: String?
    var savedAt: Date
}

/// batch42（反馈3）：全平台浏览记录（整帖快照，
/// 详情打开即记，四平台统一；此前只有知乎历史页）。
struct UnifiedHistoryRecord: Identifiable, Codable, Hashable, Sendable {
    var id: String { postKey }
    var postKey: String
    var post: UnifiedPost
    var viewedAt: Date
}

/// batch42（反馈5）：本地收藏夹。默认收藏恒在；
/// 收藏存整帖全文（此前只存 id 键集合，收藏页
/// 无正文可显、收藏了不显示）。
struct UnifiedFavoriteFolder: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var name: String
    var createdAt: Date
    static let defaultID = "default"
}

struct UnifiedFavoriteRecord: Identifiable, Codable, Hashable, Sendable {
    var id: String { postKey }
    var postKey: String
    var post: UnifiedPost
    var folderID: String
    var savedAt: Date
}

@MainActor
@Observable
final class UnifiedLocalStore {
    static let shared = UnifiedLocalStore()

    private(set) var notes: [UnifiedNoteRecord] = []
    private(set) var offline: [UnifiedOfflineRecord] = []
    private(set) var history: [UnifiedHistoryRecord] = []
    private(set) var favoriteFolders: [UnifiedFavoriteFolder] = []
    private(set) var favorites: [UnifiedFavoriteRecord] = []

    private struct Payload: Codable {
        var notes: [UnifiedNoteRecord] = []
        var offline: [UnifiedOfflineRecord] = []
        var history: [UnifiedHistoryRecord] = []
        var favoriteFolders: [UnifiedFavoriteFolder] = []
        var favorites: [UnifiedFavoriteRecord] = []

        init() {}
        init(notes: [UnifiedNoteRecord],
             offline: [UnifiedOfflineRecord],
             history: [UnifiedHistoryRecord],
             favoriteFolders: [UnifiedFavoriteFolder],
             favorites: [UnifiedFavoriteRecord]) {
            self.notes = notes
            self.offline = offline
            self.history = history
            self.favoriteFolders = favoriteFolders
            self.favorites = favorites
        }
        // 旧存档缺新字段逐项兜底，不整表解码失败
        // 丢笔记/离线（batch42 新增历史/收藏字段）。
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            notes = try c.decodeIfPresent(
                [UnifiedNoteRecord].self, forKey: .notes) ?? []
            offline = try c.decodeIfPresent(
                [UnifiedOfflineRecord].self, forKey: .offline) ?? []
            history = try c.decodeIfPresent(
                [UnifiedHistoryRecord].self, forKey: .history) ?? []
            favoriteFolders = try c.decodeIfPresent(
                [UnifiedFavoriteFolder].self,
                forKey: .favoriteFolders) ?? []
            favorites = try c.decodeIfPresent(
                [UnifiedFavoriteRecord].self,
                forKey: .favorites) ?? []
        }
    }

    private var fileURL: URL {
        let base = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("unified-local-store.json")
    }

    private init() { load() }

    static func postKey(_ post: UnifiedPost) -> String {
        "\(post.id.key)|\(post.routeOwner)"
    }

    static func sourceTitle(_ post: UnifiedPost) -> String {
        if let title = post.title, !title.isEmpty { return title }
        let body = post.body.plainText
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !body.isEmpty {
            return String(body.prefix(60))
        }
        if let blocks = post.bodyBlocks {
            for block in blocks where block.kind == .text {
                if let text = block.text, !text.isEmpty {
                    return String(text.prefix(60))
                }
            }
        }
        return "\(post.id.platform.rawValue)帖子"
    }

    func note(for post: UnifiedPost) -> UnifiedNoteRecord? {
        notes.first { $0.postKey == Self.postKey(post) }
    }

    func saveNote(post: UnifiedPost, markdown: String) {
        let key = Self.postKey(post)
        let trimmed = markdown.trimmingCharacters(
            in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            notes.removeAll { $0.postKey == key }
        } else {
            let record = UnifiedNoteRecord(
                postKey: key, platform: post.id.platform,
                sourceTitle: Self.sourceTitle(post),
                markdown: markdown, post: post, updatedAt: Date())
            if let index = notes.firstIndex(where: { $0.postKey == key }) {
                notes[index] = record
            } else {
                notes.insert(record, at: 0)
            }
            notes.sort { $0.updatedAt > $1.updatedAt }
        }
        persist()
    }

    func deleteNote(_ record: UnifiedNoteRecord) {
        notes.removeAll { $0.postKey == record.postKey }
        persist()
    }

    /// 离线保存：正文全文（整帖）+ 已加载评论 + 笔记（有则一起）。
    func saveOffline(post: UnifiedPost, comments: [UnifiedComment]) {
        let key = Self.postKey(post)
        let record = UnifiedOfflineRecord(
            postKey: key, post: post, comments: comments,
            noteMarkdown: note(for: post)?.markdown, savedAt: Date())
        if let index = offline.firstIndex(where: { $0.postKey == key }) {
            offline[index] = record
        } else {
            offline.insert(record, at: 0)
        }
        offline.sort { $0.savedAt > $1.savedAt }
        persist()
    }

    func deleteOffline(_ record: UnifiedOfflineRecord) {
        offline.removeAll { $0.postKey == record.postKey }
        persist()
    }

    func isOfflineSaved(_ post: UnifiedPost) -> Bool {
        offline.contains { $0.postKey == Self.postKey(post) }
    }

    // MARK: batch42 浏览记录（全平台）

    /// 详情打开即记；同帖去重置顶，详情真值到达后
    /// 再记一次以全文快照替换列表摘要。上限 300 条。
    func recordHistory(_ post: UnifiedPost) {
        let key = Self.postKey(post)
        history.removeAll { $0.postKey == key }
        history.insert(UnifiedHistoryRecord(
            postKey: key, post: post, viewedAt: Date()), at: 0)
        if history.count > 300 {
            history = Array(history.prefix(300))
        }
        persist()
    }

    func deleteHistory(_ record: UnifiedHistoryRecord) {
        history.removeAll { $0.postKey == record.postKey }
        persist()
    }

    func clearHistory() {
        history = []
        persist()
    }

    // MARK: batch42 收藏夹

    /// 默认收藏恒在首位（旧存档无夹时补建）。
    private func ensureDefaultFolder() {
        if !favoriteFolders.contains(
            where: { $0.id == UnifiedFavoriteFolder.defaultID }) {
            favoriteFolders.insert(UnifiedFavoriteFolder(
                id: UnifiedFavoriteFolder.defaultID,
                name: "默认收藏", createdAt: .distantPast), at: 0)
        }
    }

    @discardableResult
    func createFavoriteFolder(name: String) -> UnifiedFavoriteFolder? {
        let trimmed = name.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        ensureDefaultFolder()
        let folder = UnifiedFavoriteFolder(
            id: UUID().uuidString, name: trimmed,
            createdAt: Date())
        favoriteFolders.append(folder)
        persist()
        return folder
    }

    func favorites(in folderID: String) -> [UnifiedFavoriteRecord] {
        favorites.filter { $0.folderID == folderID }
            .sorted { $0.savedAt > $1.savedAt }
    }

    func isFavorited(_ post: UnifiedPost) -> Bool {
        favorites.contains { $0.postKey == Self.postKey(post) }
    }

    /// 收藏整帖入默认夹（已在某夹时只更新快照、
    /// 不挪夹）；取消收藏删记录。
    func setFavorite(_ post: UnifiedPost, favorited: Bool) {
        setFavorite(post, favorited: favorited, folderID: nil)
    }

    /// batch59（反馈7）：收藏进指定本地夹（收藏同步关
    /// 时可选夹；folderID nil=默认夹）。已在某夹时
    /// 更新快照并按指定夹挪入；指定夹不存在回落默认夹，
    /// 不把记录丢进不存在的夹。
    func setFavorite(_ post: UnifiedPost, favorited: Bool,
                     folderID: String?) {
        let key = Self.postKey(post)
        if favorited {
            ensureDefaultFolder()
            let target = folderID.flatMap { id in
                favoriteFolders.contains { $0.id == id } ? id : nil
            } ?? UnifiedFavoriteFolder.defaultID
            if let index = favorites.firstIndex(
                where: { $0.postKey == key }) {
                favorites[index].post = post
                if folderID != nil {
                    favorites[index].folderID = target
                }
            } else {
                favorites.insert(UnifiedFavoriteRecord(
                    postKey: key, post: post,
                    folderID: target,
                    savedAt: Date()), at: 0)
            }
        } else {
            favorites.removeAll { $0.postKey == key }
        }
        persist()
    }

    func deleteFavorite(_ record: UnifiedFavoriteRecord) {
        favorites.removeAll { $0.postKey == record.postKey }
        persist()
    }

    func moveFavorite(_ record: UnifiedFavoriteRecord,
                      to folderID: String) {
        guard let index = favorites.firstIndex(
            where: { $0.postKey == record.postKey }) else { return }
        favorites[index].folderID = folderID
        persist()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let payload = try? JSONDecoder().decode(
                Payload.self, from: data) else {
            ensureDefaultFolder()
            return
        }
        notes = payload.notes
        offline = payload.offline
        history = payload.history
        favoriteFolders = payload.favoriteFolders
        favorites = payload.favorites
        ensureDefaultFolder()
    }

    private func persist() {
        let payload = Payload(
            notes: notes, offline: offline, history: history,
            favoriteFolders: favoriteFolders,
            favorites: favorites)
        guard let data = try? JSONEncoder().encode(payload) else { return }
        let url = fileURL
        // 后台原子写，不阻塞主线程；目录不存在先建。
        Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }
}

// MARK: - 笔记编辑（长文 + Markdown，本地保存）

struct UnifiedNoteEditorView: View {
    let post: UnifiedPost
    @Environment(\.dismiss) private var dismiss
    @State private var draft: String
    @State private var showingPreview = false

    init(post: UnifiedPost) {
        self.post = post
        _draft = State(initialValue:
            UnifiedLocalStore.shared.note(for: post)?.markdown ?? "")
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                Text(UnifiedLocalStore.sourceTitle(post))
                    .font(.footnote).foregroundStyle(.secondary)
                    .lineLimit(2)
                Picker("模式", selection: $showingPreview) {
                    Text("编辑").tag(false)
                    Text("预览").tag(true)
                }
                .pickerStyle(.segmented)
                if showingPreview {
                    ScrollView {
                        Text(markdownAttributed)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .scrollContentBackground(.hidden)
                    .background(Color.clear)
                } else {
                    // 原生 TextEditor 长文编辑，支持 Markdown 源码。
                    // batch25（反馈6）：无框透明融进 sheet 玻璃底，
                    // 去掉默认白框（备忘录式）。
                    TextEditor(text: $draft)
                        .font(.body)
                        .scrollContentBackground(.hidden)
                        .background(Color.clear)
                        .overlay(alignment: .topLeading) {
                            if draft.isEmpty {
                                Text("记笔记（支持 Markdown，只存本地）")
                                    .foregroundStyle(.tertiary)
                                    .padding(.top, 8).padding(.leading, 5)
                                    .allowsHitTesting(false)
                            }
                        }
                }
            }
            .padding(16)
            .navigationTitle("记笔记")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        UnifiedLocalStore.shared.saveNote(
                            post: post, markdown: draft)
                        dismiss()
                    }
                }
                // batch58：已有笔记可删除（清空保存同效，
                // 显式入口不猜）。
                if UnifiedLocalStore.shared.note(for: post) != nil {
                    ToolbarItem(placement: .destructiveAction) {
                        Button("删除笔记", role: .destructive) {
                            UnifiedLocalStore.shared.saveNote(
                                post: post, markdown: "")
                            dismiss()
                        }
                    }
                }
            }
        }
        // 点击展开：中/大两档原生 sheet，可拉到全屏长文编辑。
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var markdownAttributed: AttributedString {
        (try? AttributedString(
            markdown: draft,
            options: .init(interpretedSyntax: .full)))
            ?? AttributedString(draft)
    }
}

// MARK: - 笔记列表（我的页入口）

struct UnifiedNotesPage: View {
    @State private var store = UnifiedLocalStore.shared
    @State private var editingNote: UnifiedNoteRecord?
    /// batch59（反馈3）：点按条目打开对应页面——
    /// 作者笔记进统一作者页、主题笔记进话题类
    /// 页面、帖子笔记进原文详情；编辑走左滑/
    /// 长按菜单（此前作者/主题笔记点按进编辑）。
    /// 路由状态驱动目的地（同 batch41 口径，不在
    /// 行 label 里嵌链接、目的地不逐行预建）。
    @State private var selectedNote: UnifiedNoteRecord?

    var body: some View {
        List {
            if store.notes.isEmpty {
                UnifiedEmptyState(
                    title: "暂无笔记", systemImage: "note.text",
                    message: "在帖子详情、个人主页或话题页点「笔记」，只存本地。")
            }
            ForEach(store.notes) { note in
                Button { selectedNote = note } label: {
                    noteRow(note)
                }
                .buttonStyle(.plain)
                .swipeActions {
                    Button("删除", role: .destructive) {
                        store.deleteNote(note)
                    }
                    Button("编辑") { editingNote = note }
                        .tint(.blue)
                }
                .contextMenu {
                    Button("编辑笔记", systemImage: "pencil") {
                        editingNote = note
                    }
                    Button("删除笔记", systemImage: "trash",
                           role: .destructive) {
                        store.deleteNote(note)
                    }
                }
            }
        }
        .navigationTitle("笔记")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $selectedNote) { note in
            destination(note)
        }
        .sheet(item: $editingNote) { note in
            UnifiedNoteEditorView(post: note.post)
        }
    }

    /// 笔记关联对象目的地：作者笔记快照带完整
    /// UnifiedAuthor；主题笔记名在 rawID 后缀，
    /// 知乎 questionID/贴吧 forumID/图标在快照
    /// questionID/topics 首项（batch59 起存，旧
    /// 笔记缺失时按名搜索进话题页兜底）。
    @ViewBuilder
    private func destination(
        _ note: UnifiedNoteRecord
    ) -> some View {
        let rawID = note.post.id.rawID
        if rawID.hasPrefix("author-note:") {
            UnifiedAuthorPage(platform: note.platform,
                              author: note.post.author)
        } else if rawID.hasPrefix("topic-note:") {
            let storedName = String(
                rawID.dropFirst("topic-note:".count))
            let topicName = storedName.isEmpty
                ? note.post.author.name : storedName
            UnifiedTopicClassPage(
                platform: note.platform,
                name: topicName,
                query: topicName,
                questionID: note.post.questionID,
                forumID: note.post.topics.first?.rawID
                    .flatMap(Int64.init),
                initialIconURL: note.post.topics.first?
                    .avatarURL ?? note.post.author.avatarURL)
        } else {
            UnifiedDetailView(post: note.post)
        }
    }

    private func noteRow(_ note: UnifiedNoteRecord) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                // 上小浅字来源标题，下正常字体笔记开头。
                Text(note.sourceTitle)
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(note.headline)
                    .font(.body).lineLimit(1)
                Text(note.updatedAt.formatted(
                    date: .abbreviated, time: .shortened))
                    .font(.caption2).foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
            // batch59：点按打开对应主页/话题页/原文。
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

// MARK: - 离线缓存页（信息流式一条条排列）

struct UnifiedOfflinePage: View {
    @State private var store = UnifiedLocalStore.shared
    /// batch41（反馈1）：路由状态驱动，整卡点按进
    /// 离线详情、头像/@进主页（旧透明链接盖卡片
    /// 吞内层点按）。
    @State private var selectedRecord: UnifiedOfflineRecord?
    @State private var authorRoute: UnifiedAuthorRoute?
    @State private var mentionRoute: UnifiedMentionRoute?

    var body: some View {
        Group {
            if store.offline.isEmpty {
                UnifiedEmptyState(
                    title: "暂无离线缓存",
                    systemImage: "arrow.down.doc",
                    message: "在帖子详情底部点离线缓存，正文、评论与笔记一起存本地。")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(UnifiedSurface.feedBackground)
            } else {
                // 同统一卡片一条条排列；点开走离线快照详情
                // （正文+评论+笔记，不发请求）。
                // batch26（反馈1）：改原生 List + swipeActions
                // 左滑删除（ScrollView 无原生左滑删除）；
                // 隐藏链接箭头保信息流式卡片外观，长按删除保留。
                List {
                    ForEach(store.offline) { record in
                        UnifiedCard(
                            post: record.post,
                            onOpenAuthor: { authorRoute = $0 },
                            onMention: { mentionRoute = $0 },
                            onOpenComments: {
                                selectedRecord = record
                            })
                        .equatable()
                        .contentShape(
                            RoundedRectangle(cornerRadius: 20))
                        .onTapGesture { selectedRecord = record }
                        .listRowInsets(EdgeInsets(
                            top: 5, leading: 7, bottom: 5, trailing: 7))
                        .listRowBackground(UnifiedSurface.feedBackground)
                        .listRowSeparator(.hidden)
                        .swipeActions(edge: .trailing) {
                            Button("删除", role: .destructive) {
                                store.deleteOffline(record)
                            }
                        }
                        .contextMenu {
                            Button("删除离线缓存", role: .destructive) {
                                store.deleteOffline(record)
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(UnifiedSurface.feedBackground)
            }
        }
        .navigationTitle("离线缓存")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $selectedRecord) { record in
            UnifiedDetailView(post: record.post,
                              comments: record.comments,
                              isOfflineSnapshot: true)
        }
        .unifiedAuthorMentionDestinations(
            authorRoute: $authorRoute,
            mentionRoute: $mentionRoute)
    }
}
