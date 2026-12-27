import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import TiebaModule
import WeiboModule
import ZhihuModule

// batch31（阶段1）：关注页全双列 + 搜索页重做（话题 tab batch71 已删）。
// 顺序定死微博/贴吧/知乎/X（关注与搜索同序）。统一层行/卡
// 语义：双列格只做字段映射，点按进统一信息流（吧页/搜索流）。
// 缺接口如实占位不编造：微博关注话题、知乎关注问题、
// X 关注标签、贴吧热榜 Core 无接口，登记 MIGRATION-31。

struct FollowSearchEntry: Identifiable, Hashable, Codable {
    var platform: UnifiedPlatform
    var title: String
    var subtitle: String? = nil
    var avatarURL: URL? = nil
    /// 贴吧吧 id（进吧用）；其余 nil 走搜索流。
    var forumID: Int64? = nil
    /// 搜索流查询词；nil 用 title。
    var query: String? = nil
    /// batch47（反馈1）：知乎问题 id（编辑模式取消
    /// 关注真接口用）；旧快照无此字段解码为 nil。
    var questionID: String? = nil
    var id: String { "\(platform.rawValue)-\(forumID.map(String.init) ?? questionID ?? query ?? title)" }
}

struct EntrySection: Identifiable, Codable {
    var platform: UnifiedPlatform
    var title: String
    var entries: [FollowSearchEntry] = []
    var note: String? = nil
    var id: String { platform.rawValue + title }
}

/// batch47（反馈1）：关注块本机自定义（备注名+
/// 头图），按平台+条目 id 存，只存本机不改平台
/// 原名；关注页与本地搜索显示同步用备注名。
enum FollowCustomizationStore {
    private static let remarkKey = "following.custom.remarks.v1"

    static func key(_ entry: FollowSearchEntry) -> String {
        "\(entry.platform.rawValue)|\(entry.id)"
    }

    static func remark(_ entry: FollowSearchEntry) -> String? {
        let dict = UserDefaults.standard
            .dictionary(forKey: remarkKey) as? [String: String]
        let value = dict?[key(entry)]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (value?.isEmpty == false) ? value : nil
    }

    static func setRemark(_ entry: FollowSearchEntry,
                          _ remark: String?) {
        var dict = UserDefaults.standard
            .dictionary(forKey: remarkKey) as? [String: String]
            ?? [:]
        let value = remark?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let value, !value.isEmpty {
            dict[key(entry)] = value
        } else {
            dict.removeValue(forKey: key(entry))
        }
        UserDefaults.standard.set(dict, forKey: remarkKey)
    }

    static func displayTitle(_ entry: FollowSearchEntry) -> String {
        remark(entry) ?? entry.title
    }

    private static func imageFile(
        _ entry: FollowSearchEntry) -> URL? {
        guard let base = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask).first else { return nil }
        let dir = base.appendingPathComponent(
            "FollowCustomImages", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true)
        let safe = key(entry).unicodeScalars.map {
            CharacterSet.alphanumerics.contains($0)
                ? Character($0) : "_"
        }
        return dir.appendingPathComponent(
            String(safe) + ".jpg")
    }

    static func customImage(
        _ entry: FollowSearchEntry) -> UIImage? {
        guard let file = imageFile(entry),
              let data = try? Data(contentsOf: file)
        else { return nil }
        return UIImage(data: data)
    }

    static func setCustomImage(_ entry: FollowSearchEntry,
                               data: Data?) {
        guard let file = imageFile(entry) else { return }
        if let data, let image = UIImage(data: data),
           let jpeg = image.jpegData(compressionQuality: 0.85) {
            try? jpeg.write(to: file, options: .atomic)
        } else {
            try? FileManager.default.removeItem(at: file)
        }
    }

    static func clear(_ entry: FollowSearchEntry) {
        setRemark(entry, nil)
        setCustomImage(entry, data: nil)
    }
}

/// batch48（反馈6）：关注块手动顺序持久化。按平台
/// 存条目 id 序，拉取/快照读入时套用，新条目排
/// 在已排序之后保持原序。
enum FollowOrderStore {
    private static let key = "following.custom.order.v1"

    static func save(platform: UnifiedPlatform,
                     ids: [String]) {
        var dict = UserDefaults.standard
            .dictionary(forKey: key) as? [String: [String]]
            ?? [:]
        dict[platform.rawValue] = ids
        UserDefaults.standard.set(dict, forKey: key)
    }

    static func apply(to sections: [EntrySection])
        -> [EntrySection] {
        let dict = UserDefaults.standard
            .dictionary(forKey: key) as? [String: [String]]
            ?? [:]
        guard !dict.isEmpty else { return sections }
        return sections.map { section in
            guard let order = dict[section.platform.rawValue],
                  !order.isEmpty else { return section }
            var section = section
            let rank = Dictionary(
                uniqueKeysWithValues: order.enumerated().map {
                    ($0.element, $0.offset)
                })
            section.entries = section.entries.enumerated()
                .sorted {
                    let a = rank[$0.element.id] ?? Int.max
                    let b = rank[$1.element.id] ?? Int.max
                    return a == b
                        ? $0.offset < $1.offset : a < b
                }
                .map(\.element)
            return section
        }
    }
}

/// 双列格：头像/# 图标同尺寸（44），# 不比头像小太多
/// （琦琦定）。微博话题用 # 图标，知乎/X 同 #，贴吧吧头像。
private struct EntryCell: View {
    let entry: FollowSearchEntry
    /// batch47（反馈1）：编辑模式抖动+红色删除徽标；
    /// phase 错开各块抖动相位；customizationTick
    /// 变化时重读备注/头图。
    var isEditing: Bool = false
    var phase: Int = 0
    var customizationTick: Int = 0
    var onDelete: (() -> Void)? = nil
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion
    @State private var jiggling = false

    /// batch59 补充12/13：关注块图标同口径——
    /// 自定义头图（body 先判）> 关注固定图 > 条目
    /// 原生 > 动态缓存。此前微博/X/知乎条目无
    /// avatarURL 恒显 #，话题页抓到的图不回显。
    private var resolvedIconURL: URL? {
        UnifiedTopicIconStore.resolvedURL(
            entry.platform, entry.title, native: entry.avatarURL)
    }

    var body: some View {
        HStack(spacing: 10) {
            if let custom = FollowCustomizationStore
                .customImage(entry) {
                Image(uiImage: custom)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            } else if let avatarURL = resolvedIconURL {
                UnifiedCachedImage(
                    url: avatarURL, tier: .thumb,
                    placeholderSystemImage: "number")
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            } else {
                Image(systemName: "number")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .background(.secondary.opacity(0.10),
                                in: RoundedRectangle(cornerRadius: 10))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(FollowCustomizationStore
                    .displayTitle(entry))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                if let subtitle = entry.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
        .background(UnifiedSurface.cardBackground,
                    in: RoundedRectangle(cornerRadius: 14))
        .contentShape(Rectangle())
        .rotationEffect(.degrees(
            isEditing && !reduceMotion
                ? (jiggling ? 1.1 : -1.1) : 0))
        .overlay(alignment: .topTrailing) {
            if isEditing {
                Button {
                    onDelete?()
                } label: {
                    Image(systemName: "minus")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(Color.red, in: Circle())
                        .overlay {
                            Circle().strokeBorder(
                                Color.white.opacity(0.9),
                                lineWidth: 1.5)
                        }
                }
                .buttonStyle(.plain)
                .offset(x: 6, y: -6)
                .accessibilityLabel(
                    "删除\(FollowCustomizationStore.displayTitle(entry))")
            }
        }
        .id(customizationTick)
        .onAppear { updateJiggle() }
        .onChange(of: isEditing) { _, _ in updateJiggle() }
    }

    private func updateJiggle() {
        guard isEditing, !reduceMotion else {
            jiggling = false
            return
        }
        jiggling = phase % 2 == 0
        withAnimation(
            .easeInOut(duration: 0.14)
                .repeatForever(autoreverses: true)
                .delay(Double(phase % 4) * 0.04)) {
            jiggling.toggle()
        }
    }
}

/// batch48（反馈6）：关注块拖拽落点，拖入即让位重排。
private struct EntryDropDelegate: DropDelegate {
    let targetID: String
    @Binding var draggingEntryID: String?
    let onMove: (String, String) -> Void

    func dropEntered(info: DropInfo) {
        guard let dragging = draggingEntryID,
              dragging != targetID else { return }
        onMove(dragging, targetID)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggingEntryID = nil
        return true
    }
}

private struct SectionsView: View {
    let sections: [EntrySection]
    var tiebaHeaderAccessory: AnyView? = nil
    /// batch47（反馈1）：编辑模式——块抖动、红色
    /// 删除徽标、点块开编辑 sheet 不进信息流。
    var isEditing: Bool = false
    var customizationTick: Int = 0
    var onDeleteEntry: ((FollowSearchEntry) -> Void)? = nil
    var onEditEntry: ((FollowSearchEntry) -> Void)? = nil
    /// batch48（反馈6）：编辑模式长按拖动换位回调
    /// （拖动条目 id, 目标条目 id），同区内重排。
    var onMoveEntry: ((String, String) -> Void)? = nil
    @State private var draggingEntryID: String?

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 18) {
            ForEach(sections) { section in
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(section.title)
                            .font(.headline)
                        Spacer()
                        if section.platform == .tieba {
                            tiebaHeaderAccessory
                        }
                    }
                    if section.entries.isEmpty {
                        Text(section.note ?? "暂无内容")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        LazyVGrid(
                            columns: [GridItem(.flexible(), spacing: 10),
                                      GridItem(.flexible(), spacing: 10)],
                            spacing: 10) {
                            // batch40（反馈4）：条目 id 可能
                            // 重复（同词上榜/同吧），ForEach
                            // 用下标作 id 防重复 id 闪退。
                            ForEach(Array(section.entries.enumerated()),
                                    id: \.offset) { index, entry in
                                if isEditing {
                                    Button {
                                        onEditEntry?(entry)
                                    } label: {
                                        EntryCell(
                                            entry: entry,
                                            isEditing: true,
                                            phase: index,
                                            customizationTick:
                                                customizationTick,
                                            onDelete: {
                                                onDeleteEntry?(entry)
                                            })
                                    }
                                    .buttonStyle(.plain)
                                    // batch48（反馈6）：长按拖动
                                    // 换位，拖过其他块实时让位；
                                    // 点按仍开编辑、红-仍删除。
                                    .opacity(draggingEntryID
                                             == entry.id
                                             ? 0.55 : 1)
                                    .onDrag {
                                        draggingEntryID = entry.id
                                        return NSItemProvider(
                                            object: entry.id
                                                as NSString)
                                    }
                                    .onDrop(
                                        of: [.text],
                                        delegate: EntryDropDelegate(
                                            targetID: entry.id,
                                            draggingEntryID:
                                                $draggingEntryID,
                                            onMove: {
                                                onMoveEntry?($0, $1)
                                            }))
                                } else {
                                    NavigationLink {
                                        destination(entry)
                                    } label: {
                                        EntryCell(
                                            entry: entry,
                                            customizationTick:
                                                customizationTick)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private func destination(_ entry: FollowSearchEntry) -> some View {
        // batch59 补充12/13：透传解析后图标（固定/
        // 原生/动态），首帧直显不闪 #。
        let iconURL = UnifiedTopicIconStore.resolvedURL(
            entry.platform, entry.title, native: entry.avatarURL)
        if let forumID = entry.forumID {
            UnifiedForumFeedPage(forumID: forumID,
                                 forumName: entry.title,
                                 iconURL: iconURL)
        } else {
            UnifiedSearchFeedPage(
                platform: entry.platform,
                query: entry.query ?? entry.title,
                title: entry.title,
                topicName: entry.title,
                questionID: entry.questionID,
                topicIconURL: iconURL)
        }
    }
}


/// batch39（反馈1）：关注页预载仓。冷启开屏动画期间
/// 并行拉关注数据（壳层根 task 调用 preload），
/// 结果进内存 + 落盘快照；关注页首帧同步读快照
/// 直显真内容，不再进页第一秒看到「加载中」刷新闪。
/// 网络慢于开屏时快照兜底，后台拉完静默替换。
@MainActor
final class FollowingPreloadStore {
    static let shared = FollowingPreloadStore()

    private(set) var sections: [EntrySection]?
    private var inFlight: Task<[EntrySection], Never>?
    private static let snapshotKey = "following.sections.snapshot.v1"

    private init() {
        sections = Self.loadSnapshot()
            .map { FollowOrderStore.apply(to: $0) }
    }

    var entries: [FollowSearchEntry] {
        sections?.flatMap(\.entries) ?? []
    }

    /// 开屏预载：已在飞则等同一任务，不重复请求。
    func preload() async {
        _ = await load(force: false)
    }

    /// 拉取（force=下拉/双击刷新必拉新；非 force 且
    /// 本进程已拉过真数据直接回内存，不再闪刷新）。
    @discardableResult
    func load(force: Bool) async -> [EntrySection] {
        if let inFlight {
            return await inFlight.value
        }
        if !force, let sections, Self.hasRealContent(sections),
           loadedThisLaunch {
            return sections
        }
        let task = Task { await Self.fetchSections() }
        inFlight = task
        let fetched = FollowOrderStore.apply(
            to: await task.value)
        inFlight = nil
        sections = fetched
        loadedThisLaunch = true
        Self.saveSnapshot(fetched)
        // 吧头像预取进图片管线，进页不逐格闪图。
        let avatarURLs = fetched.flatMap(\.entries)
            .compactMap(\.avatarURL)
        if !avatarURLs.isEmpty {
            UnifiedImagePipeline.shared.prefetch(
                urls: avatarURLs, tier: .thumb)
        }
        return fetched
    }

    private var loadedThisLaunch = false

    /// batch47（反馈1）：编辑模式删除后同步预载仓
    /// 与落盘快照，返回/重进不复活已删块。
    func update(sections newSections: [EntrySection]) {
        sections = newSections
        if Self.hasRealContent(newSections) {
            Self.saveSnapshot(newSections)
        } else {
            UserDefaults.standard.removeObject(
                forKey: Self.snapshotKey)
        }
    }

    private static func hasRealContent(
        _ sections: [EntrySection]) -> Bool {
        sections.contains { !$0.entries.isEmpty }
    }

    private static func loadSnapshot() -> [EntrySection]? {
        guard let data = UserDefaults.standard.data(
                  forKey: snapshotKey),
              let sections = try? JSONDecoder().decode(
                  [EntrySection].self, from: data),
              hasRealContent(sections) else { return nil }
        return sections
    }

    private static func saveSnapshot(_ sections: [EntrySection]) {
        guard hasRealContent(sections),
              let data = try? JSONEncoder().encode(sections)
        else { return }
        UserDefaults.standard.set(data, forKey: snapshotKey)
    }

    private static func fetchSections() async -> [EntrySection] {
        async let forums = try? TiebaProvider().followedForums()
        // batch33（反馈8）：知乎关注问题错误如实进区内
        // 提示，不写死「登录后显示」误判已登录。
        let questionsResult: Result<[ZhihuFollowedQuestion], Error>
        do {
            questionsResult = .success(
                try await ZhihuProvider().followedQuestions())
        } catch {
            questionsResult = .failure(error)
        }
        let questions = try? questionsResult.get()
        let tiebaEntries = (await forums ?? []).map { forum in
            FollowSearchEntry(
                platform: .tieba, title: forum.name,
                subtitle: forum.memberCount.map { "\($0) 关注" },
                avatarURL: forum.avatarURL, forumID: forum.id)
        }
        // batch32：知乎关注问题真接口；微博话题/X 标签
        // 平台无列表接口读本地关注，如实标注本地。
        let zhihuEntries = (questions ?? []).map { q in
            FollowSearchEntry(
                platform: .zhihu, title: q.title,
                subtitle: "\(q.answerCount) 回答 · \(q.followerCount) 关注",
                query: q.title,
                questionID: q.id.isEmpty ? nil : q.id)
        }
        let weiboEntries = UnifiedLocalTopicStore.topics(.weibo).map {
            FollowSearchEntry(platform: .weibo, title: "#\($0)#",
                              subtitle: "本地关注", query: "#\($0)#")
        }
        // batch37：X 标签区在关注页（本地关注口径）。
        let xEntries = UnifiedLocalTopicStore.topics(.x).map { name in
            let title = name.hasPrefix("#") ? name : "#\(name)"
            return FollowSearchEntry(platform: .x, title: title,
                                     subtitle: "本地关注",
                                     query: title)
        }
        return [
            EntrySection(platform: .weibo, title: "微博话题",
                         entries: weiboEntries,
                         note: "在详情话题卡点「关注」后显示在这里"),
            EntrySection(platform: .tieba, title: "贴吧",
                         entries: tiebaEntries,
                         note: "登录后显示关注的吧"),
            EntrySection(platform: .zhihu, title: "知乎问题",
                         entries: zhihuEntries,
                         note: zhihuNote(questionsResult)),
            EntrySection(platform: .x, title: "X 标签",
                         entries: xEntries,
                         note: "在详情话题卡点「关注」后显示在这里"),
        ]
    }

    private static func zhihuNote(
        _ result: Result<[ZhihuFollowedQuestion], Error>) -> String {
        switch result {
        case .success:
            return "暂无关注的问题"
        case .failure(let error):
            let text = error.localizedDescription
            if text.contains("登录") {
                return "登录后显示关注的问题"
            }
            return "关注的问题加载失败：\(text)"
        }
    }
}

/// 搜索流目的地：统一信息流，平台只注入搜索数据。
struct UnifiedSearchFeedPage: View {
    let platform: UnifiedPlatform
    let query: String
    let title: String
    /// batch34（反馈1）：话题/超话/问题/标签语境进页带
    /// 话题头（关注+屏蔽，长题截断留按钮）；纯搜索词
    /// 进页 topicName=nil 不显头。
    var topicName: String? = nil
    var questionID: String? = nil
    /// batch58（反馈4）：入口已加载话题图标透传。
    var topicIconURL: URL? = nil
    @State private var model: UnifiedFeedModel

    init(platform: UnifiedPlatform, query: String, title: String,
         topicName: String? = nil, questionID: String? = nil,
         topicIconURL: URL? = nil) {
        self.platform = platform
        self.query = query
        self.title = title
        self.topicName = topicName
        self.questionID = questionID
        self.topicIconURL = topicIconURL
        _model = State(initialValue: UnifiedFeedModel {
            switch platform {
            case .weibo:
                return (try? await WeiboProvider().search(query: query))
                    ?? FeedPage(degradedNote: "微博搜索失败")
            case .tieba:
                return (try? await TiebaProvider().search(query: query))
                    ?? FeedPage(degradedNote: "贴吧搜索失败")
            case .zhihu:
                return (try? await ZhihuProvider().search(query: query))
                    ?? FeedPage(degradedNote: "知乎搜索失败")
            case .x:
                return (try? await XProvider().search(query: query))
                    ?? FeedPage(degradedNote: "X 搜索失败")
            case .rss:
                return (try? await RSSProvider().search(query: query))
                    ?? FeedPage(degradedNote: "RSS 搜索失败")
            }
        })
    }

    var body: some View {
        Group {
            if let topicName {
                // batch53（反馈2）：话题类页面统一顶栏
                // + 热门/最新横滑。
                UnifiedTopicClassPage(
                    platform: platform, name: topicName,
                    query: query, questionID: questionID,
                    initialIconURL: topicIconURL)
            } else {
                UnifiedFeedView(model: model,
                                registerDestinations: false)
            }
        }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .tabBar)
            // batch33（反馈10+补充）：搜索/话题流底栏必须
            // 存在，退出后恢复；返回组件不再藏底栏。
            .background(InteractivePopEnabler(hidesTabBar: false))
            .background(TabBarVisibilityRestorer())
    }
}

// MARK: - 关注页内容

/// batch47（反馈1）：关注块编辑 sheet——换头图
/// （PhotosPicker 相册选图）、备注改名、恢复默认；
/// 全部只存本机，不改平台原名/原图。
private struct FollowEntryEditSheet: View {
    let entry: FollowSearchEntry
    var onChanged: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var remark: String = ""
    @State private var pickerItem: PhotosPickerItem?
    @State private var tick = 0

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        if let custom = FollowCustomizationStore
                            .customImage(entry) {
                            Image(uiImage: custom)
                                .resizable().scaledToFill()
                                .frame(width: 56, height: 56)
                                .clipShape(RoundedRectangle(
                                    cornerRadius: 12))
                        } else if let avatarURL = entry.avatarURL {
                            UnifiedCachedImage(
                                url: avatarURL, tier: .thumb)
                                .frame(width: 56, height: 56)
                                .clipShape(RoundedRectangle(
                                    cornerRadius: 12))
                        } else {
                            Image(systemName: "number")
                                .font(.system(size: 30,
                                              weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 56, height: 56)
                                .background(
                                    .secondary.opacity(0.10),
                                    in: RoundedRectangle(
                                        cornerRadius: 12))
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(FollowCustomizationStore
                                .displayTitle(entry))
                                .font(.headline)
                            Text("\(entry.platform.rawValue) · \(entry.title)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .id(tick)
                }
                Section("备注名") {
                    TextField("备注名（空=恢复原名）",
                              text: $remark)
                    Button("保存备注") {
                        FollowCustomizationStore.setRemark(
                            entry, remark)
                        tick += 1
                        onChanged()
                    }
                    if FollowCustomizationStore.remark(entry) != nil {
                        Button("恢复原名", role: .destructive) {
                            remark = ""
                            FollowCustomizationStore.setRemark(
                                entry, nil)
                            tick += 1
                            onChanged()
                        }
                    }
                }
                Section("头图") {
                    PhotosPicker(
                        selection: $pickerItem,
                        matching: .images) {
                        Label("从相册换头图",
                              systemImage: "photo.on.rectangle")
                    }
                    if FollowCustomizationStore
                        .customImage(entry) != nil {
                        Button("恢复默认头图",
                               role: .destructive) {
                            FollowCustomizationStore
                                .setCustomImage(entry, data: nil)
                            tick += 1
                            onChanged()
                        }
                    }
                }
            }
            .navigationTitle("编辑关注")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .onAppear {
                remark = FollowCustomizationStore
                    .remark(entry) ?? ""
            }
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item
                        .loadTransferable(type: Data.self) {
                        FollowCustomizationStore
                            .setCustomImage(entry, data: data)
                        tick += 1
                        onChanged()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct FollowingContentView: View {
    var refreshRequest: Int = 0
    /// 已关注条目回填父页（胶囊本地搜索过滤用）。
    @Binding var entries: [FollowSearchEntry]
    /// batch47（反馈1）：编辑模式（父页顶栏编辑钮）。
    @Binding var isEditing: Bool
    @State private var editingEntry: FollowSearchEntry?
    @State private var pendingDelete: FollowSearchEntry?
    @State private var deleteMessage: String?
    @State private var customizationTick = 0

    /// batch39（反馈1）：首帧读预载仓（开屏已拉的
    /// 内存/落盘快照）直显，无快照才占位。
    @State private var sections: [EntrySection] =
        FollowingPreloadStore.shared.sections
            ?? Self.placeholderSections
    @State private var signing = false
    @State private var signMessage: String?
    /// batch33（反馈3）：当日一键签到完成态，持久化日期，
    /// 按钮变「已签到」灰色不可点，次日自动恢复。
    @State private var signedToday = Self.isSignedToday

    private static var signDateKey: String { "tieba.signAll.date" }
    private static var todayString: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = .current
        return f.string(from: Date())
    }
    private static var isSignedToday: Bool {
        UserDefaults.standard.string(forKey: signDateKey) == todayString
    }

    private static var placeholderSections: [EntrySection] {
        [
            EntrySection(platform: .weibo, title: "微博话题",
                         note: "加载中…"),
            EntrySection(platform: .tieba, title: "贴吧",
                         note: "加载中…"),
            EntrySection(platform: .zhihu, title: "知乎问题",
                         note: "加载中…"),
            EntrySection(platform: .x, title: "X 标签",
                         note: "加载中…"),
        ]
    }

    var body: some View {
        ScrollView {
            SectionsView(
                sections: sections,
                tiebaHeaderAccessory: AnyView(signAllButton),
                isEditing: isEditing,
                customizationTick: customizationTick,
                onDeleteEntry: { pendingDelete = $0 },
                onEditEntry: { editingEntry = $0 },
                onMoveEntry: { moveEntry(from: $0, to: $1) })
            // batch47（反馈1）：编辑模式点空白退出抖动
            // （块与删除徽标是按钮，点按优先不触发此手势）。
            .contentShape(Rectangle())
            .onTapGesture {
                if isEditing { isEditing = false }
            }
        }
        .background(UnifiedSurface.feedBackground)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .scrollEdgeEffectStyle(.soft, for: .bottom)
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top
        } action: { _, offset in
        }
        .refreshable { await load(force: true) }
        .task { await load(force: false) }
        .onChange(of: refreshRequest) { _, _ in
            Task { await load(force: true) }
        }
        // batch78：签到结果改小字显示，不弹必须确认的通知。
        // batch47（反馈1）：红色徽标删除先确认，写清删哪个。
        .confirmationDialog(
            pendingDelete.map {
                "删除「\(FollowCustomizationStore.displayTitle($0))」？"
            } ?? "删除？",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible) {
            Button("删除关注", role: .destructive) {
                if let entry = pendingDelete {
                    pendingDelete = nil
                    Task { await deleteEntry(entry) }
                }
            }
            Button("取消", role: .cancel) {
                pendingDelete = nil
            }
        } message: {
            Text(pendingDelete.map {
                deleteExplanation($0)
            } ?? "")
        }
        .sheet(item: $editingEntry) { entry in
            FollowEntryEditSheet(entry: entry) {
                customizationTick += 1
                entries = sections.flatMap(\.entries)
            }
        }
        .alert("删除关注", isPresented: Binding(
            get: { deleteMessage != nil },
            set: { if !$0 { deleteMessage = nil } })) {
            Button("好", role: .cancel) { deleteMessage = nil }
        } message: {
            Text(deleteMessage ?? "")
        }
    }

    /// batch48（反馈6）：编辑模式拖动换位——同区内
    /// 重排让位动画，松手即持久顺序+同步预载仓，
    /// 下次打开/刷新保持手动序。
    private func moveEntry(from draggingID: String,
                           to targetID: String) {
        guard draggingID != targetID,
              let sectionIndex = sections.firstIndex(where: {
                  $0.entries.contains { $0.id == draggingID }
                      && $0.entries.contains { $0.id == targetID }
              }),
              let from = sections[sectionIndex].entries
                  .firstIndex(where: { $0.id == draggingID }),
              let to = sections[sectionIndex].entries
                  .firstIndex(where: { $0.id == targetID })
        else { return }
        withAnimation(.snappy(duration: 0.25)) {
            let entry = sections[sectionIndex].entries
                .remove(at: from)
            sections[sectionIndex].entries.insert(entry, at: to)
        }
        FollowOrderStore.save(
            platform: sections[sectionIndex].platform,
            ids: sections[sectionIndex].entries.map(\.id))
        entries = sections.flatMap(\.entries)
        FollowingPreloadStore.shared.update(sections: sections)
    }

    private func deleteExplanation(
        _ entry: FollowSearchEntry) -> String {
        switch entry.platform {
        case .tieba:
            return "将取消关注贴吧「\(entry.title)」。"
        case .zhihu:
            return "将取消关注知乎问题「\(entry.title)」。"
        case .weibo:
            return "将删除本地关注的微博话题「\(entry.title)」。"
        case .x:
            return "将删除本地关注的 X 标签「\(entry.title)」。"
        case .rss:
            return "将删除「\(entry.title)」。"
        }
    }

    /// batch47（反馈1）：删除关注。贴吧/知乎走真接口，
    /// 微博话题/X 标签删本地关注；成功后块消失并同步
    /// 预载仓与父页条目，失败如实提示不假删。
    private func deleteEntry(_ entry: FollowSearchEntry) async {
        do {
            switch entry.platform {
            case .tieba:
                guard let forumID = entry.forumID, forumID != 0
                else {
                    throw UnifiedError.unsupported(
                        "缺少吧 id，无法取消关注，请下拉刷新后重试")
                }
                _ = try await TiebaProvider().setForumFollowed(
                    forumID: forumID, forumName: entry.title,
                    followed: false)
                removeLocalTopic(entry)
            case .zhihu:
                if let questionID = entry.questionID,
                   !questionID.isEmpty {
                    try await ZhihuProvider()
                        .setFollowingQuestion(
                            questionID: questionID,
                            following: false)
                } else if !removeLocalTopic(entry) {
                    throw UnifiedError.unsupported(
                        "缺少问题 id，无法取消关注，请下拉刷新后重试")
                }
            case .weibo, .x, .rss:
                removeLocalTopic(entry)
            }
            FollowCustomizationStore.clear(entry)
            withAnimation {
                for index in sections.indices {
                    sections[index].entries.removeAll {
                        $0.id == entry.id
                            && $0.platform == entry.platform
                    }
                }
            }
            entries = sections.flatMap(\.entries)
            FollowingPreloadStore.shared.update(sections: sections)
            customizationTick += 1
        } catch {
            deleteMessage = "删除失败：\(error.localizedDescription)"
        }
    }

    @discardableResult
    private func removeLocalTopic(
        _ entry: FollowSearchEntry) -> Bool {
        let candidates = [
            entry.query, entry.title,
            entry.title.trimmingCharacters(
                in: CharacterSet(charactersIn: "#")),
            (entry.query ?? "").trimmingCharacters(
                in: CharacterSet(charactersIn: "#")),
        ].compactMap { $0 }.filter { !$0.isEmpty }
        for name in candidates
        where UnifiedLocalTopicStore.isFollowing(
            entry.platform, name) {
            UnifiedLocalTopicStore.toggle(entry.platform, name)
            return true
        }
        return false
    }

    private var tiebaForums: [FollowSearchEntry] {
        sections.first { $0.platform == .tieba }?.entries ?? []
    }

    private var signAllButton: some View {
        VStack(alignment: .trailing, spacing: 4) {
            Button {
                Task { await signAll() }
            } label: {
                if signing {
                    ProgressView().controlSize(.small)
                } else {
                    Text(signedToday ? "已签到" : "一键签到")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(signedToday
                                         ? Color.secondary : Color.primary)
                }
            }
            .buttonStyle(.glass)
            .disabled(signing || signedToday || tiebaForums.isEmpty)
            .opacity(signedToday ? 0.55 : 1)
            // batch78：结果小字显示在按钮下方，不弹窗。
            if let signMessage {
                Text(signMessage)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }
        }
        .onAppear { signedToday = Self.isSignedToday }
    }

    /// 一键签到：逐吧签（用户点按触发），结果如实汇总，
    /// 已签到算成功，失败列吧名不假成功。
    private func signAll() async {
        signing = true
        defer { signing = false }
        let provider = TiebaProvider()
        var done = 0
        var failed: [String] = []
        for forum in tiebaForums {
            do {
                _ = try await provider.signForum(name: forum.title)
                done += 1
            } catch {
                failed.append(forum.title)
            }
        }
        if failed.isEmpty, done > 0 {
            // 全部成功（含已签到）才记当日完成态。
            UserDefaults.standard.set(
                Self.todayString, forKey: Self.signDateKey)
            signedToday = true
        }
        signMessage = failed.isEmpty
            ? "已签到 \(done) 个吧"
            : "签到 \(done) 个，失败 \(failed.count) 个：\(failed.joined(separator: "、"))"
    }

    /// batch39：数据走预载仓（开屏已预载/落盘快照
    /// 首帧直显）；非强制且本进程已拉过直接回内存，
    /// 进页不再闪刷新；下拉/双击强制拉新静默替换。
    private func load(force: Bool) async {
        let fetched = await FollowingPreloadStore.shared
            .load(force: force)
        sections = fetched
        entries = fetched.flatMap(\.entries)
    }
}

// MARK: - 搜索页内容（batch32 沿袭旧 Swift 布局）

// batch71：搜索页话题 tab 及页面逻辑彻底删除，
// 只留搜索历史胶囊描边 + 热搜双栏前 10。
// 顺序微博/贴吧/知乎/X；数据：微博热搜、贴吧
// 热门、知乎热搜词、X 趋势；点行进统一搜索流
// 并记历史。

private struct RankBadge: View {
    let rank: Int
    var body: some View {
        Text("\(rank)")
            .font(.subheadline.weight(.semibold).monospacedDigit())
            .foregroundStyle(rank <= 3 ? Color.orange : Color.secondary)
            .frame(width: 24, alignment: .center)
    }
}

private struct SearchHistoryStore {
    private static let key = "shell.searchHistory.v2"
    struct Item: Codable, Hashable {
        var platform: String
        var title: String
        var query: String
    }
    static func load() -> [Item] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let items = try? JSONDecoder().decode([Item].self, from: data)
        else { return [] }
        return items
    }
    static func record(_ entry: FollowSearchEntry) {
        var items = load().filter {
            !($0.platform == entry.platform.rawValue
              && $0.query == (entry.query ?? entry.title))
        }
        items.insert(Item(platform: entry.platform.rawValue,
                          title: entry.title,
                          query: entry.query ?? entry.title), at: 0)
        let data = try? JSONEncoder().encode(Array(items.prefix(20)))
        UserDefaults.standard.set(data, forKey: key)
    }
    static func clear() { UserDefaults.standard.removeObject(forKey: key) }
}

struct SearchContentView: View {
    // batch40（反馈3）：首帧读预载仓（进应用即加载
    // 的内存/落盘快照）直显，不再进页才拉。
    @State private var hotSections: [EntrySection] =
        SearchPreloadStore.shared.hotSections
    @State private var loaded =
        !SearchPreloadStore.shared.hotSections.isEmpty
    @State private var history: [SearchHistoryStore.Item] =
        SearchHistoryStore.load()
    // batch46（反馈8）：底栏主滚动容器登记器，同
    // UnifiedFeedView 方案；纵滚驱动底栏收缩。
    @State private var scrollRegistrar =
        ContentScrollViewRegistrar()

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                ContentScrollViewProbe(
                    registrar: scrollRegistrar)
                    .frame(height: 0)
                historySection
                if loaded {
                    ForEach(visibleSections) { section in
                        rankedSection(section)
                    }
                } else {
                    ProgressView().padding(.top, 60)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .padding(.bottom, 84)
        }
        .background(UnifiedSurface.feedBackground)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .scrollEdgeEffectStyle(.soft, for: .bottom)
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top
        } action: { _, offset in
            scrollRegistrar.activate()
        }
        .refreshable { await load(force: true) }
        .task { await load(force: false) }
        .onAppear {
            scrollRegistrar.activate()
            history = SearchHistoryStore.load()
        }
    }

    /// 热搜双栏前 10：微博/贴吧/知乎/X 顺序，
    /// 不受过滤勾选裁剪（X 未勾选仍展示趋势）。
    private var visibleSections: [EntrySection] {
        let order: [UnifiedPlatform] =
            [.weibo, .tieba, .zhihu, .x]
        return order.compactMap { platform in
            hotSections.first { $0.platform == platform }
        }
    }

    @ViewBuilder
    private var historySection: some View {
        if !history.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("搜索历史").font(.headline)
                    Spacer()
                    Button("清空") {
                        SearchHistoryStore.clear()
                        history = []
                    }
                    .font(.subheadline).foregroundStyle(.secondary)
                }
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 88), spacing: 8)],
                    alignment: .leading, spacing: 8) {
                    ForEach(Array(history.enumerated()),
                            id: \.offset) { _, item in
                        NavigationLink {
                            UnifiedSearchFeedPage(
                                platform: UnifiedPlatform(
                                    rawValue: item.platform) ?? .weibo,
                                query: item.query, title: item.title)
                        } label: {
                            // 搜索历史胶囊描边（无实心底）。
                            Text(item.title).font(.subheadline).lineLimit(1)
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .frame(maxWidth: .infinity)
                                .background(
                                    Color.primary.opacity(0.04),
                                    in: Capsule())
                                .overlay {
                                    Capsule().strokeBorder(
                                        Color.primary.opacity(0.28),
                                        lineWidth: 1)
                                        .allowsHitTesting(false)
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func rankedSection(_ section: EntrySection) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(section.title).font(.headline)
            if section.entries.isEmpty {
                Text(section.note ?? "暂无热门")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            doubleColumnHot(section)
        }
    }

    /// 双栏热搜：左栏 1-5、右栏 6-10，
    /// 排名徽标+词一行截断，不带热度尾巴挤版面。
    private func doubleColumnHot(
        _ section: EntrySection) -> some View {
        let entries = Array(section.entries.prefix(10))
        let left = Array(entries.prefix(5).enumerated())
        let right = Array(entries.dropFirst(5).enumerated())
        return HStack(alignment: .top, spacing: 16) {
            hotColumn(left, rankOffset: 0)
            hotColumn(right, rankOffset: 5)
        }
    }

    private func hotColumn(
        _ items: [(offset: Int, element: FollowSearchEntry)],
        rankOffset: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(items, id: \.offset) { index, entry in
                NavigationLink {
                    UnifiedSearchFeedPage(
                        platform: entry.platform,
                        query: entry.query ?? entry.title,
                        title: entry.title)
                    .onAppear {
                        SearchHistoryStore.record(entry)
                    }
                } label: {
                    HStack(spacing: 6) {
                        RankBadge(rank: rankOffset + index + 1)
                        Text(entry.title)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if items.isEmpty {
                Color.clear.frame(height: 1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func load(force: Bool) async {
        hotSections = await SearchPreloadStore.shared
            .load(force: force)
        loaded = true
        history = SearchHistoryStore.load()
    }
}



/// batch71：搜索页预载仓只拉热榜（话题页
/// 已删）。进应用即加载，内存 + 落盘快照首帧
/// 直显；单飞合并，刷新失败/取消保留旧好数据。
@MainActor
final class SearchPreloadStore {
    static let shared = SearchPreloadStore()

    private(set) var hotSections: [EntrySection] = []
    private var inFlight: Task<[EntrySection], Never>?
    private var loadedThisLaunch = false
    private static let snapshotKey = "search.hot.snapshot.v2"

    private init() {
        if let data = UserDefaults.standard.data(
               forKey: Self.snapshotKey),
           let snapshot = try? JSONDecoder().decode(
               [EntrySection].self, from: data) {
            hotSections = snapshot
        }
    }

    func preload() async { _ = await load(force: false) }

    @discardableResult
    func load(force: Bool) async -> [EntrySection] {
        if let inFlight {
            return await inFlight.value
        }
        if !force, loadedThisLaunch, !hotSections.isEmpty {
            return hotSections
        }
        let task = Task { await Self.fetchSections() }
        inFlight = task
        let fetched = await task.value
        inFlight = nil
        // 失败/取消的分区（空条目）保留旧好数据。
        hotSections = Self.merge(old: hotSections, new: fetched)
        loadedThisLaunch = true
        saveSnapshot()
        return hotSections
    }

    private static func merge(old: [EntrySection],
                              new: [EntrySection]) -> [EntrySection] {
        new.map { section in
            if section.entries.isEmpty,
               let previous = old.first(where: {
                   $0.platform == section.platform
                       && $0.title == section.title
               }), !previous.entries.isEmpty {
                return previous
            }
            var deduped = section
            var seen = Set<String>()
            deduped.entries = section.entries.filter {
                seen.insert($0.id).inserted
            }
            return deduped
        }
    }

    private func saveSnapshot() {
        guard hotSections.contains(where: { !$0.entries.isEmpty }),
              let data = try? JSONEncoder().encode(hotSections)
        else { return }
        UserDefaults.standard.set(data, forKey: Self.snapshotKey)
    }

    private static func fetchSections() async -> [EntrySection] {
        async let weiboHot = try? WeiboProvider().hotSearch()
        async let tiebaHot = try? TiebaProvider().hotTopics()
        async let zhihuWords = try? ZhihuProvider().hotSearchWords()
        async let xTrends = try? XProvider().trendWords()
        let weibo = await weiboHot ?? []
        let tieba = await tiebaHot ?? []
        let words = await zhihuWords ?? []
        let trends = await xTrends ?? []

        let weiboEntries = weibo.map { item in
            FollowSearchEntry(
                platform: .weibo, title: item.word,
                subtitle: [item.badge,
                           item.heat.map { "热度 \($0)" }]
                    .compactMap { $0 }.joined(separator: " · "),
                query: item.query.isEmpty ? item.word : item.query)
        }
        let tiebaEntries = tieba.map { topic in
            FollowSearchEntry(
                platform: .tieba, title: topic.name,
                subtitle: topic.discussNum > 0
                    ? "\(topic.discussNum) 讨论" : nil,
                query: topic.name)
        }
        let zhihuWordEntries = words.map {
            FollowSearchEntry(platform: .zhihu, title: $0, query: $0)
        }
        let xEntries = trends.map { word in
            FollowSearchEntry(platform: .x, title: word, query: word)
        }

        return [
            EntrySection(platform: .weibo, title: "微博热搜",
                         entries: weiboEntries,
                         note: "热榜加载失败"),
            EntrySection(platform: .tieba, title: "贴吧热门",
                         entries: tiebaEntries,
                         note: "热榜加载失败"),
            EntrySection(platform: .zhihu, title: "知乎热搜",
                         entries: zhihuWordEntries,
                         note: "热榜加载失败"),
            EntrySection(platform: .x, title: "X 趋势",
                         entries: xEntries,
                         note: "热榜加载失败"),
        ]
    }
}

/// batch36（阶段2补充4）：全局搜索结果——各平台用户 +
/// 信息。用户由搜索结果帖作者去重（平台无统一用户搜索
/// 接口时不编造），点用户进统一作者主页，点信息进统一
/// 搜索流。顺序微博/贴吧/知乎/X，底栏必须存在。
struct UnifiedGlobalSearchPage: View {
    let query: String
    /// batch39（反馈3）：下沉搜索过滤多选，默认
    /// 不勾 X（未勾选零请求）；只搜/只显勾选平台。
    var platformFilter: Set<UnifiedPlatform> =
        [.weibo, .tieba, .zhihu]
    @State private var users: [UnifiedPlatform: [UnifiedAuthor]] = [:]
    @State private var counts: [UnifiedPlatform: Int] = [:]
    @State private var notes: [UnifiedPlatform: String] = [:]
    @State private var loaded = false

    private var platforms: [UnifiedPlatform] {
        UnifiedPlatform.socialCases.filter {
            platformFilter.contains($0)
        }
    }

    var body: some View {
        List {
            ForEach(platforms, id: \.self) { platform in
                Section(platform.rawValue) {
                    if !loaded {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("搜索中…").foregroundStyle(.secondary)
                        }
                    } else {
                        if let note = notes[platform] {
                            Text(note).font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        ForEach(users[platform] ?? [], id: \.id) { user in
                            // batch59 补充11：搜索结果用户行
                            // 同款关注+屏蔽（regular 档，
                            // 「用户」徽标让位按钮）。
                            HStack(spacing: 8) {
                                NavigationLink {
                                    UnifiedAuthorPage(platform: platform,
                                                      author: user)
                                } label: {
                                    UnifiedListRow(
                                        author: user, title: user.name,
                                        subtitle: user.handle)
                                }
                                .layoutPriority(0)
                                UnifiedAuthorFollowBlockButtons(
                                    platform: platform, author: user)
                                    .layoutPriority(1)
                            }
                        }
                        NavigationLink {
                            UnifiedSearchFeedPage(
                                platform: platform, query: query,
                                title: "\(platform.rawValue) · \(query)")
                        } label: {
                            Label("查看\(platform.rawValue)信息\(counts[platform].map { "（\($0) 条）" } ?? "")",
                                  systemImage: "doc.text.magnifyingglass")
                        }
                    }
                }
            }
        }
        .navigationTitle("搜索：\(query)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .tabBar)
        .background(TabBarVisibilityRestorer())
        .task { await load() }
    }

    private func load() async {
        await withTaskGroup(
            of: (UnifiedPlatform, [UnifiedAuthor], Int, String?).self
        ) { group in
            for platform in platforms {
                group.addTask {
                    let provider = UnifiedProviderRegistry
                        .provider(for: platform)
                    do {
                        let page = try await provider.search(query: query)
                        var seen = Set<String>()
                        let found = page.posts.compactMap { post
                            -> UnifiedAuthor? in
                            let author = post.author
                            guard !author.id.isEmpty,
                                  seen.insert(author.id).inserted
                            else { return nil }
                            return author
                        }
                        return (platform, Array(found.prefix(5)),
                                page.posts.count, page.degradedNote)
                    } catch {
                        return (platform, [], 0,
                                "\(platform.rawValue)搜索失败：\(UnifiedErrorMessage.text(for: error, platform: platform))")
                    }
                }
            }
            for await (platform, found, count, note) in group {
                users[platform] = found
                counts[platform] = count
                notes[platform] = note
            }
        }
        loaded = true
    }
}
