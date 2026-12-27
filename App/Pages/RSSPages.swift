import SwiftUI
import ImageIO
import UniformTypeIdentifiers
import UIKit

extension UTType {
    /// batch79：OPML 文件类型（Info.plist 同步声明
    /// UTImportedTypeDeclarations）。此前 fileImporter
    /// 只给 .xml/.plainText/.data，.opml 文件在文件
    /// 选择器里进文件夹后不可选（灰色）。
    static var opml: UTType {
        UTType(importedAs: "org.opml.opml", conformingTo: .xml)
    }
}

// batch42（反馈11）：底栏 RSS 订阅模块。粘贴网页
// 或 Feed 地址自动探测 RSS/Atom、OPML 导入导出。
// batch43：顶栏中搜索栏搜近七天、右圆钮原生
// Toggle 全部/未读切换；信息流清阅式大圆角容器
// （insetGrouped）来源·时间·绿点+大标题+右缩略图
// +分隔线、已读变灰；长按未读/收藏/离线缓存；
// 文章详情走统一详情（同其他平台布局/悬浮栏/图片
// 处理，无评论区）；RSS 页右上更多菜单进订阅
// 项目（名称/备注/链接，右上 + 添加）。数据全存
// 本机（Application Support/rss-store.json），
// 无账号无同步不编造，底栏常驻。

struct RSSFeedRecord: Identifiable, Codable, Hashable, Sendable {
    var id: String { urlString }
    var urlString: String
    var title: String
    var siteURLString: String? = nil
    var addedAt: Date
    var lastFetchedAt: Date? = nil
    var lastError: String? = nil
    /// batch43：订阅备注（可选字段，旧存档兼容）。
    var note: String? = nil
    /// batch53（反馈4）：Feed 自带图标（channel image/
    /// Atom logo/icon），可选字段旧存档兼容。
    var iconURLString: String? = nil
    /// batch79：OPML 文件夹（outline 分组，嵌套以
    /// 「/」连接）；可选字段旧存档兼容。
    var folder: String? = nil

    /// batch54（反馈3）：头像只用源提供的图
    /// （channel image/itunes:image/logo/icon 等，
    /// 每次打开应用刷新抓取更新），不猜 favicon
    /// （此前一源抓错一源没抓到）；无图首字色块。
    var iconURL: URL? {
        // batch55（反馈2）：http 图被 ATS 拦加载成
        // 色块，升级 https 再显。
        guard var url = iconURLString.flatMap(URL.init(string:))
        else { return nil }
        if url.scheme == "http" {
            var c = URLComponents(url: url,
                                  resolvingAgainstBaseURL: false)
            c?.scheme = "https"
            url = c?.url ?? url
        }
        return url
    }
}

/// batch53（反馈4）：订阅图标非隔离缓存（详情映射
/// 在非 MainActor 上下文读，UserDefaults 字典）。
enum RSSIconCache {
    private static let key = "rss.feedIcons.v1"
    static func iconURL(feedID: String) -> URL? {
        let dict = UserDefaults.standard.dictionary(forKey: key)
            as? [String: String] ?? [:]
        if let value = dict[feedID],
           let url = URL(string: value) { return url }
        return nil
    }
    static func record(feeds: [RSSFeedRecord]) {
        var dict: [String: String] = [:]
        for feed in feeds {
            if let url = feed.iconURL {
                dict[feed.id] = url.absoluteString
            }
        }
        UserDefaults.standard.set(dict, forKey: key)
    }
}

struct RSSArticleRecord: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var feedID: String
    var feedTitle: String
    var title: String
    var linkString: String? = nil
    var author: String? = nil
    var publishedAt: Date? = nil
    var fetchedAt: Date
    var summaryText: String = ""
    var contentHTML: String = ""
    var imageURLString: String? = nil
    /// batch44（反馈3）：头图真实宽高（feed 声明），
    /// 详情按真实比例锁框；可选字段旧存档兼容。
    var imageWidth: Int? = nil
    var imageHeight: Int? = nil
    var isRead: Bool = false
    var isStarred: Bool = false
    /// batch43：离线缓存标记（可选，旧存档兼容）。
    var isOfflineSaved: Bool? = nil

    var linkURL: URL? { linkString.flatMap(URL.init(string:)) }
    var imageURL: URL? { imageURLString.flatMap(URL.init(string:)) }
    var displayDate: Date { publishedAt ?? fetchedAt }
}

@MainActor
@Observable
final class RSSStore {
    static let shared = RSSStore()

    private(set) var feeds: [RSSFeedRecord] = []
    private(set) var articles: [RSSArticleRecord] = []
    private(set) var isRefreshing = false

    var unreadCount: Int { articles.filter { !$0.isRead }.count }

    private struct Payload: Codable {
        var feeds: [RSSFeedRecord] = []
        var articles: [RSSArticleRecord] = []
    }

    private var fileURL: URL {
        FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask)[0]
            .appendingPathComponent("rss-store.json")
    }

    private init() { load() }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let payload = try? JSONDecoder()
                .decode(Payload.self, from: data)
        else { return }
        feeds = payload.feeds
        articles = payload.articles
    }

    private func save() {
        // batch54（反馈3）：图标缓存同步落盘，
        // 详情映射读得到（此前 record 从未调用）。
        RSSIconCache.record(feeds: feeds)
        let payload = Payload(feeds: feeds, articles: articles)
        guard let data = try? JSONEncoder().encode(payload)
        else { return }
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }

    func articles(scope: RSSScope) -> [RSSArticleRecord] {
        let sorted = articles.sorted {
            $0.displayDate > $1.displayDate
        }
        switch scope {
        case .today:
            return sorted.filter {
                Calendar.current.isDateInToday($0.displayDate)
            }
        case .unread:
            return sorted.filter { !$0.isRead }
        case .starred:
            return sorted.filter(\.isStarred)
        case .subscriptions:
            return sorted
        }
    }

    func articles(feedID: String) -> [RSSArticleRecord] {
        articles.filter { $0.feedID == feedID }
            .sorted { $0.displayDate > $1.displayDate }
    }

    func unreadCount(feedID: String) -> Int {
        articles.filter { $0.feedID == feedID && !$0.isRead }.count
    }

    /// 添加订阅：输入可为 Feed 地址或网页地址
    /// （自动探测 alternate link 与常见路径）。
    func addSubscription(input: String, name: String? = nil,
                         note: String? = nil,
                         folder: String? = nil) async throws {
        let trimmed = input.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw RSSStoreError.message("请输入订阅地址")
        }
        var text = trimmed
        if !text.lowercased().hasPrefix("http://"),
           !text.lowercased().hasPrefix("https://") {
            text = "https://" + text
        }
        guard let url = URL(string: text) else {
            throw RSSStoreError.message("地址格式不正确")
        }
        let resolved = try await RSSFetcher.resolveFeedURL(url)
        if feeds.contains(where: { $0.urlString == resolved.absoluteString }) {
            throw RSSStoreError.message("该订阅已存在")
        }
        let parsed = try await RSSFetcher.fetch(resolved)
        let customName = name?.trimmingCharacters(
            in: .whitespacesAndNewlines) ?? ""
        let feed = RSSFeedRecord(
            urlString: resolved.absoluteString,
            title: !customName.isEmpty ? customName
                : parsed.title.isEmpty
                ? (resolved.host ?? "未命名订阅") : parsed.title,
            siteURLString: parsed.siteURL?.absoluteString,
            addedAt: Date(), lastFetchedAt: Date(),
            note: note?.trimmingCharacters(
                in: .whitespacesAndNewlines),
            iconURLString: parsed.iconURL?.absoluteString,
            folder: folder?.trimmingCharacters(
                in: .whitespacesAndNewlines)
                .nonEmptyOrNil)
        feeds.append(feed)
        merge(parsed.articles, feed: feed)
        save()
    }

    func removeFeed(_ feed: RSSFeedRecord) {
        feeds.removeAll { $0.id == feed.id }
        articles.removeAll { $0.feedID == feed.id }
        save()
    }

    func refreshAll() async {
        guard !isRefreshing, !feeds.isEmpty else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        for feed in feeds {
            await refresh(feed)
        }
        save()
    }

    func refresh(_ feed: RSSFeedRecord) async {
        guard let url = URL(string: feed.urlString) else { return }
        do {
            let parsed = try await RSSFetcher.fetch(url)
            if let index = feeds.firstIndex(where: { $0.id == feed.id }) {
                if !parsed.title.isEmpty {
                    feeds[index].title = parsed.title
                }
                feeds[index].lastFetchedAt = Date()
                feeds[index].lastError = nil
                if let icon = parsed.iconURL {
                    feeds[index].iconURLString = icon.absoluteString
                }
                if feeds[index].siteURLString == nil {
                    feeds[index].siteURLString =
                        parsed.siteURL?.absoluteString
                }
            }
            if let current = feeds.first(where: { $0.id == feed.id }) {
                merge(parsed.articles, feed: current)
            }
        } catch {
            if let index = feeds.firstIndex(where: { $0.id == feed.id }) {
                feeds[index].lastError = error.localizedDescription
            }
        }
        save()
    }

    /// 合并新文章：同 id 保留已读/收藏状态，
    /// 每源保留最近 200 篇（收藏不淘汰）。
    private func merge(_ incoming: [RSSArticleRecord],
                       feed: RSSFeedRecord) {
        var byID = Dictionary(
            uniqueKeysWithValues: articles.map { ($0.id, $0) })
        for var article in incoming {
            article.feedID = feed.id
            article.feedTitle = feed.title
            if let old = byID[article.id] {
                article.isRead = old.isRead
                article.isStarred = old.isStarred
                article.isOfflineSaved = old.isOfflineSaved
                article.fetchedAt = old.fetchedAt
            }
            byID[article.id] = article
        }
        var all = Array(byID.values)
        let feedArticles = all.filter { $0.feedID == feed.id }
            .sorted { $0.displayDate > $1.displayDate }
        if feedArticles.count > 200 {
            let drop = Set(feedArticles.dropFirst(200)
                .filter { !$0.isStarred }.map(\.id))
            all.removeAll { drop.contains($0.id) }
        }
        articles = all
    }

    func setRead(_ article: RSSArticleRecord, read: Bool) {
        guard let index = articles.firstIndex(
            where: { $0.id == article.id }) else { return }
        articles[index].isRead = read
        save()
    }

    func toggleStarred(_ article: RSSArticleRecord) {
        guard let index = articles.firstIndex(
            where: { $0.id == article.id }) else { return }
        articles[index].isStarred.toggle()
        save()
    }

    func article(id: String) -> RSSArticleRecord? {
        articles.first { $0.id == id }
    }

    /// batch43：近七天（含今天）文章，搜索/全部/
    /// 未读都在此范围内过滤。
    func recentArticles(query: String = "",
                        unreadOnly: Bool = false)
        -> [RSSArticleRecord]
    {
        let start = Calendar.current.date(
            byAdding: .day, value: -6,
            to: Calendar.current.startOfDay(for: Date()))
            ?? .distantPast
        let needle = query.trimmingCharacters(
            in: .whitespacesAndNewlines)
        return articles
            .filter { $0.displayDate >= start }
            .filter { !unreadOnly || !$0.isRead }
            .filter {
                needle.isEmpty
                    || $0.title.localizedCaseInsensitiveContains(needle)
                    || $0.summaryText
                        .localizedCaseInsensitiveContains(needle)
                    || $0.feedTitle
                        .localizedCaseInsensitiveContains(needle)
                    || ($0.author ?? "")
                        .localizedCaseInsensitiveContains(needle)
            }
            .sorted { $0.displayDate > $1.displayDate }
    }

    func removeArticle(_ article: RSSArticleRecord) {
        articles.removeAll { $0.id == article.id }
        save()
    }

    func setOfflineSaved(_ article: RSSArticleRecord) {
        guard let index = articles.firstIndex(
            where: { $0.id == article.id }) else { return }
        articles[index].isOfflineSaved = true
        save()
    }

    func setStarred(articleID: String, starred: Bool) {
        guard let index = articles.firstIndex(
            where: { $0.id == articleID }) else { return }
        articles[index].isStarred = starred
        save()
    }

    func updateFeed(id: String, name: String, note: String,
                    folder: String = "") {
        guard let index = feeds.firstIndex(where: { $0.id == id })
        else { return }
        let trimmedName = name.trimmingCharacters(
            in: .whitespacesAndNewlines)
        if !trimmedName.isEmpty { feeds[index].title = trimmedName }
        feeds[index].note = note.trimmingCharacters(
            in: .whitespacesAndNewlines)
        feeds[index].folder = folder.trimmingCharacters(
            in: .whitespacesAndNewlines).nonEmptyOrNil
        for i in articles.indices
        where articles[i].feedID == id {
            articles[i].feedTitle = feeds[index].title
        }
        save()
    }

    /// batch44（反馈5）：顶栏全部/未读圆钮长按
    /// 一键已读（近七天范围内，与页面口径一致）。
    @discardableResult
    func markAllRecentRead() -> Int {
        let ids = Set(recentArticles().map(\.id))
        var changed = 0
        for index in articles.indices
        where ids.contains(articles[index].id)
            && !articles[index].isRead {
            articles[index].isRead = true
            changed += 1
        }
        if changed > 0 { save() }
        return changed
    }

    func markAllRead(scope: RSSScope) {
        let ids = Set(articles(scope: scope).map(\.id))
        for index in articles.indices where ids.contains(articles[index].id) {
            articles[index].isRead = true
        }
        save()
    }

    /// batch79：OPML 导入做全——解析 outline 层级
    /// （文件夹/标题/xmlUrl/htmlUrl），导入前选择页
    /// 按文件夹勾选，选中才逐个添加；已存在跳过、
    /// 失败如实汇总，不假成功。
    func importEntries(
        _ entries: [OPMLImportEntry]
    ) async -> OPMLImportResult {
        var result = OPMLImportResult()
        for entry in entries {
            if feeds.contains(where: {
                $0.urlString == entry.xmlURL
            }) {
                result.skipped.append(entry.title)
                continue
            }
            do {
                try await addSubscription(
                    input: entry.xmlURL,
                    name: entry.title,
                    folder: entry.folder)
                result.added.append(entry.title)
            } catch {
                result.failed.append(
                    "\(entry.title)：\(error.localizedDescription)")
            }
        }
        return result
    }

    /// batch79：导出按文件夹嵌套 outline，还原
    /// 导入时的分组；属性值完整 XML 转义。
    func exportOPML() -> Data {
        func esc(_ value: String) -> String {
            value.replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
                .replacingOccurrences(of: "\"", with: "&quot;")
        }
        func outline(_ feed: RSSFeedRecord, indent: String)
            -> String
        {
            var line = indent
                + "<outline type=\"rss\" text=\"\(esc(feed.title))\""
                + " title=\"\(esc(feed.title))\""
                + " xmlUrl=\"\(esc(feed.urlString))\""
            if let site = feed.siteURLString {
                line += " htmlUrl=\"\(esc(site))\""
            }
            return line + "/>"
        }
        var lines = [
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?>",
            "<opml version=\"2.0\"><head><title>Swifth RSS</title></head><body>",
        ]
        let grouped = Dictionary(grouping: feeds) {
            $0.folder ?? ""
        }
        for feed in grouped[""] ?? [] {
            lines.append(outline(feed, indent: "  "))
        }
        for folder in grouped.keys.filter({ !$0.isEmpty })
            .sorted() {
            lines.append(
                "  <outline text=\"\(esc(folder))\" title=\"\(esc(folder))\">")
            for feed in grouped[folder] ?? [] {
                lines.append(outline(feed, indent: "    "))
            }
            lines.append("  </outline>")
        }
        lines.append("</body></opml>")
        return Data(lines.joined(separator: "\n").utf8)
    }

}

extension String {
    var nonEmptyOrNil: String? { isEmpty ? nil : self }
}

enum RSSStoreError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        if case .message(let text) = self { return text }
        return nil
    }
}

enum RSSScope: Int, CaseIterable {
    case today, unread, starred, subscriptions
    var title: String {
        switch self {
        case .today: return "今天"
        case .unread: return "未读"
        case .starred: return "收藏"
        case .subscriptions: return "订阅"
        }
    }
}

// MARK: - 抓取与解析（RSS 2.0 / Atom）

enum RSSFetcher {
    struct ParsedFeed {
        var title: String
        var siteURL: URL?
        var iconURL: URL? = nil
        var articles: [RSSArticleRecord]
    }

    static func fetch(_ url: URL) async throws -> ParsedFeed {
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) Swifth RSS",
            forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared
            .data(for: request)
        if let http = response as? HTTPURLResponse,
           !(200..<300).contains(http.statusCode) {
            throw RSSStoreError.message(
                "订阅源返回 HTTP \(http.statusCode)")
        }
        guard var parsed = RSSXMLParser.parse(data, feedURL: url)
        else {
            throw RSSStoreError.message(
                "无法识别该地址的 RSS/Atom 内容")
        }
        // batch55/57：图标候选链逐个验证可达可解码
        // 再用。知乎日报真因：站点 shortcut icon 是
        // http://static.daily.zhihu.com/favicon.ico，
        // 该子域 https 连不上（实测 000），升 https
        // 后恒色块；https://daily.zhihu.com/favicon.ico
        // 实测 200。候选序：feed 自带图→站点页
        // og/apple-touch/icon link（全量）→站点根
        // /favicon.ico→feed 域根 /favicon.ico，
        // http 候选升 https 验证，不过换下一个。
        // 虎扑候选首个即过，行为不变。
        parsed.iconURL = await validatedIconURL(
            parsed: parsed, feedURL: url)
        UnifiedDiagLog.log("rss-icon",
            "feed=\(url.host ?? "-") iconHost=\(parsed.iconURL?.host ?? "nil") scheme=\(parsed.iconURL?.scheme ?? "-")")
        return parsed
    }

    /// 网页地址自动探测：先试原地址是 Feed；
    /// 是网页则找 alternate link，再试常见路径。
    static func resolveFeedURL(_ url: URL) async throws -> URL {
        if (try? await fetch(url)) != nil { return url }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        if let (data, _) = try? await URLSession.shared
            .data(for: request),
           let html = String(data: data, encoding: .utf8) {
            for candidate in alternateFeedLinks(in: html, base: url) {
                if (try? await fetch(candidate)) != nil {
                    return candidate
                }
            }
        }
        for path in ["/feed", "/rss.xml", "/atom.xml",
                     "/feed.xml", "/index.xml"] {
            if let candidate = URL(
                string: path, relativeTo: url)?.absoluteURL,
               (try? await fetch(candidate)) != nil {
                return candidate
            }
        }
        throw RSSStoreError.message(
            "未在该地址找到 RSS/Atom 订阅源")
    }

    /// batch57：图标候选验证——GET 200 且
    /// CGImageSource 可解码才采用（.ico 亦可）。
    static func validatedIconURL(
        parsed: ParsedFeed, feedURL: URL) async -> URL? {
        var candidates: [URL] = []
        if let icon = parsed.iconURL { candidates.append(icon) }
        let site = parsed.siteURL ?? feedURL
        candidates += await siteIconCandidates(site)
        if let host = site.host,
           let root = URL(string: "https://\(host)/favicon.ico") {
            candidates.append(root)
        }
        if let host = feedURL.host, host != site.host,
           let root = URL(string: "https://\(host)/favicon.ico") {
            candidates.append(root)
        }
        var seen = Set<String>()
        for candidate in candidates {
            var url = candidate
            if url.scheme == "http" {
                var c = URLComponents(url: url,
                                      resolvingAgainstBaseURL: false)
                c?.scheme = "https"
                url = c?.url ?? url
            }
            guard seen.insert(url.absoluteString).inserted
            else { continue }
            if await isLoadableImage(url) { return url }
            UnifiedDiagLog.log("rss-icon",
                "candidate rejected host=\(url.host ?? "-") path=\(url.path)")
        }
        return nil
    }

    private static func isLoadableImage(_ url: URL) async -> Bool {
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) Swifth RSS",
            forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared
            .data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              !data.isEmpty,
              CGImageSourceCreateWithData(data as CFData, nil) != nil
        else { return false }
        return true
    }

    /// 站点页提供的图标候选（全量按序）：og:image、
    /// apple-touch-icon、icon link。
    static func siteIconCandidates(_ site: URL) async -> [URL] {
        var request = URLRequest(url: site)
        request.timeoutInterval = 12
        request.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) Swifth RSS",
            forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared
            .data(for: request),
              let html = String(data: data, encoding: .utf8)
        else { return [] }
        let patterns = [
            #"<meta[^>]+property=["']og:image["'][^>]*content=["']([^"']+)["']"#,
            #"<meta[^>]+content=["']([^"']+)["'][^>]*property=["']og:image["']"#,
            #"<link[^>]+rel=["'][^"']*apple-touch-icon[^"']*["'][^>]*href=["']([^"']+)["']"#,
            #"<link[^>]+href=["']([^"']+)["'][^>]*rel=["'][^"']*apple-touch-icon[^"']*["']"#,
            #"<link[^>]+rel=["'][^"']*icon[^"']*["'][^>]*href=["']([^"']+)["']"#,
            #"<link[^>]+href=["']([^"']+)["'][^>]*rel=["'][^"']*icon[^"']*["']"#,
        ]
        var urls: [URL] = []
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(
                pattern: pattern, options: [.caseInsensitive])
            else { continue }
            let range = NSRange(html.startIndex..., in: html)
            for match in regex.matches(in: html, range: range) {
                if let r = Range(match.range(at: 1), in: html),
                   let url = URL(string: String(html[r]),
                                 relativeTo: site)?.absoluteURL {
                    urls.append(url)
                }
            }
        }
        return urls
    }

    static func alternateFeedLinks(in html: String,
                                   base: URL) -> [URL] {
        var urls: [URL] = []
        let pattern =
            #"<link[^>]+(?:type=["']application/(?:rss|atom)\+xml["'][^>]*href=["']([^"']+)["']|href=["']([^"']+)["'][^>]*type=["']application/(?:rss|atom)\+xml["'])"#
        guard let regex = try? NSRegularExpression(
            pattern: pattern, options: [.caseInsensitive])
        else { return [] }
        let range = NSRange(html.startIndex..., in: html)
        for match in regex.matches(in: html, range: range) {
            for group in 1...2 where match.range(at: group).location != NSNotFound {
                if let r = Range(match.range(at: group), in: html),
                   let url = URL(string: String(html[r]),
                                 relativeTo: base)?.absoluteURL {
                    urls.append(url)
                }
            }
        }
        return urls
    }

    /// batch79：OPML 结构化解析（系统 XMLParser，
    /// 实体自动解码）：无 xmlUrl 的 outline 是文件
    /// 夹（嵌套路径以「/」连接），有 xmlUrl 的是
    /// 订阅（标题取 title/text，站点取 htmlUrl）。
    static func parseOPML(_ data: Data) -> [OPMLImportEntry] {
        OPMLParser.parse(data)
    }

}

/// XMLParser 同步解析 RSS channel/item 与 Atom
/// feed/entry；content:encoded / content 全文保留。
final class RSSXMLParser: NSObject, XMLParserDelegate {
    private var feedTitle = ""
    private var siteURL: URL?
    private var iconURL: URL?
    private var inChannelImage = false
    private var articles: [RSSArticleRecord] = []
    private var current: [String: String] = [:]
    private var inItem = false
    private var element = ""
    private var text = ""
    private let feedURL: URL

    private init(feedURL: URL) { self.feedURL = feedURL }

    static func parse(_ data: Data, feedURL: URL)
        -> RSSFetcher.ParsedFeed?
    {
        let delegate = RSSXMLParser(feedURL: feedURL)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.shouldProcessNamespaces = false
        guard parser.parse(),
              !delegate.articles.isEmpty
                || !delegate.feedTitle.isEmpty
        else { return nil }
        return RSSFetcher.ParsedFeed(
            title: delegate.feedTitle,
            siteURL: delegate.siteURL,
            iconURL: delegate.iconURL,
            articles: delegate.articles)
    }

    func parser(_ parser: XMLParser,
                didStartElement elementName: String,
                namespaceURI: String?,
                qualifiedName qName: String?,
                attributes attributeDict: [String: String] = [:]) {
        element = elementName.lowercased()
        text = ""
        if element == "item" || element == "entry" {
            inItem = true
            current = [:]
        }
        if element == "image" && !inItem {
            inChannelImage = true
            // batch54（反馈3）：源提供的矩形图——
            // itunes:image/image 的 href 属性形式。
            if iconURL == nil, let href = attributeDict["href"] {
                iconURL = URL(string: href,
                              relativeTo: feedURL)?.absoluteURL
            }
        }
        if !inItem, iconURL == nil,
           ["itunes:image", "webfeeds:icon",
            "webfeeds:cover", "media:thumbnail",
            "media:content"].contains(element),
           let href = attributeDict["href"]
               ?? attributeDict["url"] {
            iconURL = URL(string: href,
                          relativeTo: feedURL)?.absoluteURL
        }
        if element == "link", let href = attributeDict["href"] {
            // Atom link href（rel=alternate 为文章/站点）。
            let rel = attributeDict["rel"] ?? "alternate"
            if rel == "alternate" {
                if inItem {
                    current["link"] = href
                } else if siteURL == nil {
                    siteURL = URL(string: href)
                }
            }
        }
        if element == "enclosure" || element == "media:content"
            || element == "media:thumbnail" {
            // batch44（反馈3）：多图候选取高清——此前
            // 后到覆盖先到，media:thumbnail 小图常把
            // media:content 大图顶掉，详情拉满宽糊成
            // 一片。按声明宽比较，thumbnail 权重最低，
            // 无宽高时 enclosure/media:content 优先。
            if let url = attributeDict["url"],
               (attributeDict["type"]?.hasPrefix("image") == true
                || element != "enclosure") {
                let width = Int(attributeDict["width"] ?? "")
                let score = (width ?? 0) * 10
                    + (element == "media:thumbnail" ? 0 : 1)
                let best = Int(current["imageScore"] ?? "") ?? -1
                if score >= best {
                    current["imageScore"] = String(score)
                    current["image"] = url
                    current["imageWidth"] =
                        attributeDict["width"]
                    current["imageHeight"] =
                        attributeDict["height"]
                }
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        text += String(data: CDATABlock, encoding: .utf8) ?? ""
    }

    func parser(_ parser: XMLParser,
                didEndElement elementName: String,
                namespaceURI: String?,
                qualifiedName qName: String?) {
        let name = elementName.lowercased()
        let value = text.trimmingCharacters(
            in: .whitespacesAndNewlines)
        defer { text = "" }
        if name == "item" || name == "entry" {
            inItem = false
            appendArticle()
            return
        }
        if name == "image" { inChannelImage = false }
        guard !value.isEmpty else { return }
        if inItem {
            switch name {
            case "title": current["title"] = value
            case "link": current["link"] = value
            case "guid", "id": current["guid"] = value
            case "description", "summary":
                if current["summary"] == nil {
                    current["summary"] = value
                }
            case "content:encoded", "content":
                current["content"] = value
            case "pubdate", "published", "updated", "dc:date":
                if current["date"] == nil || name != "updated" {
                    current["date"] = value
                }
            case "author", "dc:creator", "name":
                if current["author"] == nil {
                    current["author"] = value
                }
            default: break
            }
        } else {
            switch name {
            case "title":
                if feedTitle.isEmpty && !inChannelImage {
                    feedTitle = value
                }
            case "link":
                if siteURL == nil && !inChannelImage {
                    siteURL = URL(string: value)
                }
            case "url" where inChannelImage:
                if iconURL == nil {
                    iconURL = URL(string: value,
                                  relativeTo: feedURL)?.absoluteURL
                }
            case "logo", "icon", "webfeeds:icon",
                 "webfeeds:cover", "itunes:image":
                if iconURL == nil {
                    iconURL = URL(string: value,
                                  relativeTo: feedURL)?.absoluteURL
                }
            default: break
            }
        }
    }

    private func appendArticle() {
        let title = current["title"] ?? ""
        let link = current["link"]
        guard !title.isEmpty || link != nil else { return }
        let content = current["content"] ?? current["summary"] ?? ""
        let guid = current["guid"] ?? link ?? title
        let firstImage = RSSHTML.firstImage(in: content)
        let image = current["image"] ?? firstImage?.url
        let imageWidth = current["image"] != nil
            ? Int(current["imageWidth"] ?? "")
            : firstImage?.width
        let imageHeight = current["image"] != nil
            ? Int(current["imageHeight"] ?? "")
            : firstImage?.height
        articles.append(RSSArticleRecord(
            id: "\(feedURL.absoluteString)|\(guid)",
            feedID: feedURL.absoluteString,
            feedTitle: feedTitle,
            title: title.isEmpty ? "（无标题）" : title,
            linkString: link,
            author: current["author"],
            publishedAt: current["date"].flatMap(RSSHTML.parseDate),
            fetchedAt: Date(),
            summaryText: RSSHTML.plainText(
                current["summary"] ?? content),
            contentHTML: content,
            imageURLString: image,
            imageWidth: imageWidth,
            imageHeight: imageHeight))
    }
}

/// HTML 正文清洗：段落与图片抽取、纯文本、日期解析。
enum RSSHTML {
    struct Block: Identifiable {
        enum Kind {
            case text(String)
            case image(URL, width: Int?, height: Int?)
        }
        let id: Int
        let kind: Kind
    }

    /// batch44（反馈3）：img 标签解析——srcset 取
    /// 最大档（高清）、data-src 兜底懒加载、width/
    /// height 声明透传锁真实比例；1x1 追踪像素跳过。
    static func imageInfo(fromTag tag: String)
        -> (url: String, width: Int?, height: Int?)?
    {
        func attr(_ name: String) -> String? {
            let pattern = name + #"=["']([^"']+)["']"#
            guard let regex = try? NSRegularExpression(
                pattern: pattern, options: [.caseInsensitive]),
                  let match = regex.firstMatch(
                    in: tag,
                    range: NSRange(tag.startIndex..., in: tag)),
                  let range = Range(match.range(at: 1), in: tag)
            else { return nil }
            return String(tag[range])
        }
        var url = attr("src")
        if let srcset = attr("srcset") {
            // srcset 形如 "a.jpg 320w, b.jpg 1080w"，
            // 取宽度描述最大的一档。
            var bestWidth = -1
            for candidate in srcset.split(separator: ",") {
                let parts = candidate.split(separator: " ")
                guard let first = parts.first else { continue }
                var width = 0
                if parts.count > 1, parts[1].hasSuffix("w") {
                    width = Int(parts[1].dropLast()) ?? 0
                }
                if width >= bestWidth {
                    bestWidth = width
                    url = String(first)
                }
            }
        }
        if url == nil || url?.hasPrefix("data:") == true {
            url = attr("data-src") ?? attr("data-original") ?? url
        }
        guard let url, !url.hasPrefix("data:") else { return nil }
        let width = attr("width").flatMap { Int($0) }
        let height = attr("height").flatMap { Int($0) }
        if let width, let height, width <= 2, height <= 2 {
            return nil
        }
        return (url, width, height)
    }

    static func blocks(from html: String) -> [Block] {
        var result: [Block] = []
        var working = html
        // 图片先占位抽出，保序混排。
        let imgPattern = #"<img[^>]*>"#
        if let regex = try? NSRegularExpression(
            pattern: imgPattern, options: [.caseInsensitive]) {
            var pieces: [(Range<String.Index>, String)] = []
            let range = NSRange(working.startIndex..., in: working)
            for match in regex.matches(in: working, range: range) {
                if let full = Range(match.range, in: working) {
                    pieces.append((full, String(working[full])))
                }
            }
            var cursor = working.startIndex
            for (full, tag) in pieces {
                appendText(String(working[cursor..<full.lowerBound]),
                           into: &result)
                if let info = imageInfo(fromTag: tag),
                   let url = URL(string: info.url),
                   url.scheme == "http" || url.scheme == "https" {
                    result.append(Block(
                        id: result.count,
                        kind: .image(url, width: info.width,
                                     height: info.height)))
                }
                cursor = full.upperBound
            }
            appendText(String(working[cursor...]), into: &result)
            return result
        }
        appendText(working, into: &result)
        working = ""
        _ = working
        return result
    }

    private static func appendText(_ html: String,
                                   into result: inout [Block]) {
        for paragraph in plainParagraphs(html) {
            result.append(Block(id: result.count,
                                kind: .text(paragraph)))
        }
    }

    static func plainParagraphs(_ html: String) -> [String] {
        var text = html
        for tag in ["</p>", "</div>", "</li>", "</h1>", "</h2>",
                    "</h3>", "</h4>", "<br>", "<br/>", "<br />"] {
            text = text.replacingOccurrences(
                of: tag, with: "\n", options: .caseInsensitive)
        }
        text = stripTags(text)
        return text.split(separator: "\n")
            .map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            .filter { !$0.isEmpty }
    }

    static func plainText(_ html: String) -> String {
        plainParagraphs(html).joined(separator: " ")
    }

    static func stripTags(_ html: String) -> String {
        var text = html
        if let regex = try? NSRegularExpression(
            pattern: "<[^>]+>", options: []) {
            text = regex.stringByReplacingMatches(
                in: text,
                range: NSRange(text.startIndex..., in: text),
                withTemplate: " ")
        }
        let entities = [
            "&nbsp;": " ", "&amp;": "&", "&lt;": "<",
            "&gt;": ">", "&quot;": "\"", "&#39;": "'",
            "&apos;": "'", "&hellip;": "…", "&mdash;": "—",
        ]
        for (entity, value) in entities {
            text = text.replacingOccurrences(of: entity, with: value)
        }
        return text
    }

    static func firstImage(in html: String)
        -> (url: String, width: Int?, height: Int?)?
    {
        let pattern = #"<img[^>]*>"#
        guard let regex = try? NSRegularExpression(
            pattern: pattern, options: [.caseInsensitive])
        else { return nil }
        for match in regex.matches(
            in: html,
            range: NSRange(html.startIndex..., in: html)) {
            if let full = Range(match.range, in: html),
               let info = imageInfo(
                   fromTag: String(html[full])) {
                return info
            }
        }
        return nil
    }

    static func parseDate(_ text: String) -> Date? {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime,
                             .withFractionalSeconds]
        if let date = iso.date(from: text) { return date }
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: text) { return date }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["EEE, dd MMM yyyy HH:mm:ss Z",
                       "EEE, dd MMM yyyy HH:mm:ss zzz",
                       "dd MMM yyyy HH:mm:ss Z",
                       "yyyy-MM-dd HH:mm:ss"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) {
                return date
            }
        }
        return nil
    }
}

// MARK: - 文章 → 统一帖映射 + RSS Provider（batch43）

extension RSSArticleRecord {
    /// 详情走统一层：标题/正文块/图片/悬浮栏同其他
    /// 平台；作者=订阅源，原文链接进 source.rawID
    /// （复制链接/分享取此），无评论区由详情
    /// hidesComments 控制。
    var unifiedPost: UnifiedPost {
        let html = contentHTML.isEmpty ? summaryText : contentHTML
        var blocks: [UnifiedBodyBlock] = []
        var media: [UnifiedMedia] = []
        for block in RSSHTML.blocks(from: html) {
            switch block.kind {
            case .text(let text):
                blocks.append(UnifiedBodyBlock(
                    kind: .text, text: text))
            case .image(let url, let width, let height):
                let item = UnifiedMedia(
                    kind: .image, url: url,
                    width: width, height: height)
                blocks.append(UnifiedBodyBlock(
                    kind: .image, media: item))
                if !media.contains(item) { media.append(item) }
            }
        }
        if let imageURL,
           !media.contains(where: { $0.url == imageURL }) {
            let item = UnifiedMedia(
                kind: .image, url: imageURL,
                width: imageWidth, height: imageHeight)
            media.insert(item, at: 0)
            blocks.insert(UnifiedBodyBlock(
                kind: .image, media: item), at: 0)
        }
        if let linkString, !linkString.isEmpty {
            blocks.append(UnifiedBodyBlock(
                kind: .text, text: "原文：\(linkString)"))
        }
        var post = UnifiedPost(
            id: UnifiedPostID(platform: .rss, rawID: id),
            author: UnifiedAuthor(
                id: feedID, name: feedTitle,
                avatarURL: RSSIconCache.iconURL(feedID: feedID)),
            createdAt: displayDate,
            title: title,
            body: RichText(plain: summaryText),
            media: media,
            bodyBlocks: blocks.isEmpty ? nil : blocks)
        post.metaText = author
        post.source = UnifiedSourceRef(
            name: feedTitle, rawID: linkString)
        post.viewerState.isCollected = isStarred
        post.viewerState.isLiked =
            UnifiedLocalLikes.isLiked(post.id)
        post.viewerState.isFollowingAuthor =
            UnifiedLocalFollows.isFollowing(
                .rss, authorID: feedID)
        return post
    }
}

/// RSS 本地 Provider：无账号，写操作全留本地
/// （点赞本地集、收藏同步订阅星标、关注本地关注）。
struct RSSProvider: PlatformContentProvider {
    var platform: UnifiedPlatform { .rss }
    var collectRequiresLogin: Bool { false }

    func feed(mode: FeedMode, cursor: String?)
        async throws -> FeedPage
    {
        let posts = await MainActor.run {
            RSSStore.shared.recentArticles().map(\.unifiedPost)
        }
        return FeedPage(posts: posts)
    }

    func detail(postID: UnifiedPostID) async throws -> UnifiedPost {
        guard let post = await MainActor.run(body: {
            RSSStore.shared.article(id: postID.rawID)?.unifiedPost
        }) else {
            throw UnifiedError.unsupported("文章不存在，订阅可能已被删除")
        }
        return post
    }

    func comments(postID: UnifiedPostID, cursor: String?)
        async throws -> [UnifiedComment]
    { [] }

    func search(query: String) async throws -> FeedPage {
        let posts = await MainActor.run {
            RSSStore.shared.recentArticles(query: query)
                .map(\.unifiedPost)
        }
        return FeedPage(posts: posts)
    }

    func account() async -> UnifiedAccount {
        UnifiedAccount(platform: .rss)
    }

    func setLiked(postID: UnifiedPostID, liked: Bool) async throws {
        UnifiedLocalLikes.setLiked(postID, liked: liked)
    }

    func setCollected(postID: UnifiedPostID, collected: Bool)
        async throws
    {
        await MainActor.run {
            RSSStore.shared.setStarred(
                articleID: postID.rawID, starred: collected)
        }
    }

    func setFollowingAuthor(_ author: UnifiedAuthor,
                            following: Bool) async throws {
        UnifiedLocalFollows.setFollowing(
            .rss, author: author, following: following)
    }

    func authorProfileInfo(author: UnifiedAuthor,
                           routeOwner: String)
        async -> UnifiedAuthorProfile
    {
        let feed = await MainActor.run {
            RSSStore.shared.feeds.first { $0.id == author.id }
        }
        var profile = UnifiedAuthorProfile(author: author)
        profile.bio = feed?.note
        profile.note = feed.map {
            "RSS 订阅 · \($0.urlString)"
        }
        return profile
    }

    func authorFeedPage(author: UnifiedAuthor,
                        routeOwner: String, cursor: String?)
        async throws -> FeedPage
    {
        let posts = await MainActor.run {
            RSSStore.shared.articles(feedID: author.id)
                .map(\.unifiedPost)
        }
        return FeedPage(posts: posts)
    }
}

// MARK: - RSS 模块页（batch43：搜索近七天 + 全部/未读）

struct RSSPage: View {
    @State private var store = RSSStore.shared
    /// batch66（定案）：中间胶囊全部/已读切换
    /// （0 全部 / 1 只看已读），搜索框撤出顶栏。
    @State private var modeSelection = 0
    /// batch68：顶栏跟手横滑——progress 0=全部
    /// 1=已读，页面跟手、原生选中块过半滑动。
    @State private var modeProgress: CGFloat = 0
    @State private var showingAdd = false
    @State private var showingImporter = false
    @State private var message: String?
    @State private var articleRoute: RSSArticleRoute?

    private func articles(mode: Int) -> [RSSArticleRecord] {
        let all = store.recentArticles(query: "",
                                       unreadOnly: false)
        return mode == 1 ? all.filter(\.isRead) : all
    }

    var body: some View {
        NavigationStack {
            // batch69：改用首页同款原生横向分页容器
            // TopBarModeContainer（scrollTarget paging
            // 跟手吸附、progress 驱动原生分段），
            // 撤 batch68 自绘 HStack offset 双 List
            // （横滑重叠残影、顶栏样式与主页不一致
            // 根源）。手势定案（batch71）：横滑切
            // 全部/已读、纵滑列表、长按弹三键、
            // 点按进正文。
            TopBarModeContainer(
                selection: $modeSelection,
                progress: $modeProgress) {
                rssList(mode: 0)
            } second: {
                rssList(mode: 1)
            }
            .toolbar(.visible, for: .tabBar)
            .background(TabBarVisibilityRestorer())
            .moduleTopBar(title: "RSS") {
                // batch76 回退 71：中间 38% 胶囊
                // 下划线分段全部/已读，页面 paging
                // 跟手、progress 同源驱动下划线。
                TopBarSegmentedCapsule(
                    labels: ["全部", "已读"],
                    progress: modeProgress
                ) { index in
                    withAnimation(ModuleTopBarMetrics.spring) {
                        modeSelection = index
                    }
                }
            } circleButton: {
                // 右更多圆钮：清阅式菜单（订阅管理/
                // 添加/OPML 导入导出/一键已读/刷新）。
                Menu {
                    NavigationLink {
                        RSSSubscriptionsPage()
                    } label: {
                        Label("订阅管理",
                              systemImage: "list.bullet")
                    }
                    Button { showingAdd = true } label: {
                        Label("添加订阅",
                              systemImage: "plus")
                    }
                    Button { showingImporter = true } label: {
                        Label("导入 OPML",
                              systemImage: "square.and.arrow.down")
                    }
                    ShareLink(
                        item: OPMLExportFile(
                            data: store.exportOPML()),
                        preview: SharePreview(
                            "Swifth RSS 订阅.opml")) {
                        Label("导出 OPML",
                              systemImage: "square.and.arrow.up")
                    }
                    Button {
                        let changed =
                            store.markAllRecentRead()
                        message = changed > 0
                            ? "已将近七天 \(changed) 篇标为已读"
                            : "近七天没有未读文章"
                    } label: {
                        Label("一键已读",
                              systemImage: "checkmark.circle")
                    }
                    Button {
                        Task { await store.refreshAll() }
                    } label: {
                        Label("刷新全部",
                              systemImage: "arrow.clockwise")
                    }
                } label: {
                    TopBarCircleIcon(systemName: "ellipsis")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("更多")
            }
            .navigationDestination(item: $articleRoute) { route in
                RSSArticlePage(articleID: route.id)
            }
            .sheet(isPresented: $showingAdd) {
                RSSSubscriptionFormView()
            }
            .rssOPMLImporter(
                isPresented: $showingImporter,
                message: $message)
            .unifiedToastMessage($message)
            .task {
                let stale = store.feeds.contains {
                    ($0.lastFetchedAt ?? .distantPast)
                        < Date().addingTimeInterval(-1800)
                }
                if stale { await store.refreshAll() }
            }
        }
    }
}


extension RSSPage {
    @ViewBuilder
    fileprivate func rssList(mode: Int) -> some View {
        let list = articles(mode: mode)
        List {
            if store.feeds.isEmpty {
                ContentUnavailableView {
                    Label("还没有订阅",
                          systemImage: "dot.radiowaves.up.forward")
                } description: {
                    Text("添加订阅后，近七天文章会出现在这里。订阅在右上更多菜单管理。")
                } actions: {
                    Button("添加订阅") { showingAdd = true }
                        .buttonStyle(.glassProminent)
                }
                .listRowSeparator(.hidden)
            } else if list.isEmpty {
                ContentUnavailableView(
                    mode == 1 ? "没有已读文章" : "近七天没有文章",
                    systemImage: mode == 1
                        ? "checkmark.circle" : "tray",
                    description: Text(
                        "下拉刷新订阅，或在右上更多菜单添加订阅。"))
                    .listRowSeparator(.hidden)
            } else {
                Section {
                    ForEach(list) { article in
                        RSSArticleRowButton(
                            article: article,
                            onOpen: {
                                articleRoute =
                                    RSSArticleRoute(id: article.id)
                            },
                            onMessage: { message = $0 })
                    }
                } header: {
                    HStack(spacing: 8) {
                        Text(mode == 1 ? "已读" : "最新")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.primary)
                        Text(mode == 1
                             ? "\(list.count) 篇"
                             : "\(store.unreadCount) 篇未读")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .textCase(nil)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .scrollEdgeEffectStyle(.soft, for: .bottom)
        .scrollContentBackground(.hidden)
        .background(UnifiedSurface.feedBackground)
        .refreshable { await store.refreshAll() }
    }
}

struct RSSArticleRoute: Identifiable, Hashable {
    let id: String
}

/// 文章行按钮 + 长按菜单三键（未读/收藏/
/// 离线缓存），RSS 页与单订阅文章页共用。
/// batch71 手势定案：横滑切全部/已读（分页
/// 容器）、纵滑列表、长按弹三键、点按进
/// 正文；撤右缘 swipeActions 三键与锁分页。
struct RSSArticleRowButton: View {
    let article: RSSArticleRecord
    let onOpen: () -> Void
    var onMessage: ((String) -> Void)? = nil
    @State private var store = RSSStore.shared

    var body: some View {
        Button(action: onOpen) {
            RSSArticleRow(article: article)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                store.setRead(article, read: false)
                onMessage?("已标为未读")
            } label: {
                Label("未读", systemImage: "circle")
            }
            Button {
                store.toggleStarred(article)
                onMessage?(article.isStarred
                           ? "已取消收藏" : "已收藏")
            } label: {
                Label("收藏", systemImage: "star")
            }
            Button {
                UnifiedLocalStore.shared.saveOffline(
                    post: article.unifiedPost, comments: [])
                store.setOfflineSaved(article)
                onMessage?("已离线缓存，可在「我的」离线缓存查看")
            } label: {
                Label(article.isOfflineSaved == true
                      ? "已缓存" : "离线缓存",
                      systemImage: "arrow.down.doc")
            }
        }
    }
}

/// 文章行（清阅式，batch43）：来源图标+名称·时间+
/// 未读绿点，大标题两行，右方形圆角缩略图；
/// 已读标题变灰。行间分隔线由 insetGrouped 给。
/// batch53（反馈4）+batch54（反馈3）：RSS 头像
/// 只用源提供的图，无图/抓不到名称首字色块；
/// 图片走统一缓存落盘。
struct RSSFeedAvatarView: View {
    let title: String
    let iconURL: URL?
    var size: CGFloat = 36
    var body: some View {
        Group {
            if let iconURL {
                UnifiedCachedImage(url: iconURL, tier: .thumb)
                    .id(iconURL.absoluteString)
            } else {
                Text(String(title.prefix(1)))
                    .font(.system(size: size * 0.45, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.unifiedAccent.opacity(0.85))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.25))
    }
}

struct RSSArticleRow: View {
    let article: RSSArticleRecord
    @State private var store = RSSStore.shared

    private var timeText: String {
        let date = article.displayDate
        if Calendar.current.isDateInToday(date) {
            return date.formatted(
                .dateTime.hour().minute())
        }
        return date.formatted(
            .dateTime.month().day().hour().minute())
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    RSSFeedAvatarView(
                        title: article.feedTitle,
                        iconURL: store.feeds.first {
                            $0.id == article.feedID
                        }?.iconURL,
                        size: 18)
                    Text(article.feedTitle)
                        .lineLimit(1)
                    Text("·")
                    Text(timeText)
                    if !article.isRead {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 8, height: 8)
                    }
                    if article.isStarred {
                        Image(systemName: "star.fill")
                            .foregroundStyle(.orange)
                    }
                    if article.isOfflineSaved == true {
                        Image(systemName: "arrow.down.doc.fill")
                            .foregroundStyle(.green)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                Text(article.title)
                    .font(.system(
                        size: 17,
                        weight: article.isRead
                            ? .regular : .semibold))
                    .foregroundStyle(article.isRead
                                     ? Color.secondary
                                     : Color.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
            if let imageURL = article.imageURL {
                UnifiedCachedImage(url: imageURL, tier: .thumb)
                    .frame(width: 72, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(.vertical, 4)
    }
}

struct RSSFeedRow: View {
    let feed: RSSFeedRecord
    let unread: Int
    var body: some View {
        HStack(spacing: 12) {
            RSSFeedAvatarView(title: feed.title,
                              iconURL: feed.iconURL, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(feed.title)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                if let note = feed.note, !note.isEmpty {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text(feed.lastError.map { "更新失败：\($0)" }
                     ?? feed.urlString)
                    .font(.caption)
                    .foregroundStyle(feed.lastError == nil
                                     ? Color.secondary : Color.red)
                    .lineLimit(1)
            }
            Spacer()
            if unread > 0 {
                Text("\(unread)")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .glassEffect(.regular, in: .capsule)
            }
        }
    }
}

/// 单订阅文章页（从订阅项目点入）。
struct RSSFeedArticlesPage: View {
    let feed: RSSFeedRecord
    @State private var store = RSSStore.shared
    @State private var articleRoute: RSSArticleRoute?
    @State private var message: String?

    var body: some View {
        List {
            let list = store.articles(feedID: feed.id)
            if list.isEmpty {
                ContentUnavailableView(
                    "暂无文章", systemImage: "doc.text",
                    description: Text("下拉刷新该订阅。"))
                    .listRowSeparator(.hidden)
            } else {
                Section {
                    ForEach(list) { article in
                        RSSArticleRowButton(
                            article: article,
                            onOpen: {
                                articleRoute =
                                    RSSArticleRoute(id: article.id)
                            },
                            onMessage: { message = $0 })
                    }
                } header: {
                    if let note = feed.note, !note.isEmpty {
                        Text(note).textCase(nil)
                    }
                } footer: {
                    Text(feed.urlString)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(UnifiedSurface.feedBackground)
        .refreshable {
            if let current = store.feeds.first(
                where: { $0.id == feed.id }) {
                await store.refresh(current)
            }
        }
        .navigationTitle(feed.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .tabBar)
        .background(TabBarVisibilityRestorer())
        .navigationDestination(item: $articleRoute) { route in
            RSSArticlePage(articleID: route.id)
        }
        .unifiedToastMessage($message)
    }
}

/// 文章详情（batch43）：同其他平台统一详情布局、
/// 底部悬浮栏、图片处理，只是没有评论区；
/// 打开即标已读。
struct RSSArticlePage: View {
    let articleID: String
    @State private var store = RSSStore.shared

    var body: some View {
        // batch45（反馈2）：与信息流统一 push——
        // 目的地直达 UnifiedDetailView（同 feed
        // navigationDestination 路由），不再 Group 包裹。
        Group {
            if let article = store.article(id: articleID) {
                UnifiedDetailView(
                    post: article.unifiedPost.stablePushCopy(),
                    hidesComments: true)
                    .task {
                        if !article.isRead {
                            store.setRead(article, read: true)
                        }
                        // batch43（反馈9）：RSS 阅读放
                        // 浏览记录（统一详情亦记，此处
                        // 明确保底，同帖去重置顶）。
                        UnifiedLocalStore.shared.recordHistory(
                            article.unifiedPost)
                    }
            } else {
                ContentUnavailableView(
                    "文章不存在", systemImage: "doc.text",
                    description: Text("订阅可能已被删除。"))
                    .toolbar(.visible, for: .tabBar)
                    .background(TabBarVisibilityRestorer())
            }
        }
    }
}

// MARK: - 订阅管理（RSS 页更多菜单，batch43）

/// 订阅项目列表：名称/备注/链接，右上 + 添加，
/// 点项目进其文章，左滑编辑/删除，OPML 导入导出。
struct RSSSubscriptionsPage: View {
    @State private var store = RSSStore.shared
    /// batch79：订阅管理按 OPML 文件夹分组显示。
    private var folderGroups:
        [(name: String, feeds: [RSSFeedRecord])]
    {
        let grouped = Dictionary(grouping: store.feeds) {
            $0.folder ?? ""
        }
        return grouped.keys
            .sorted { ($0.isEmpty ? 1 : 0, $0)
                < ($1.isEmpty ? 1 : 0, $1) }
            .map { (name: $0, feeds: grouped[$0] ?? []) }
    }
    @State private var showingAdd = false
    @State private var editingFeed: RSSFeedRecord?
    @State private var showingImporter = false
    @State private var message: String?

    var body: some View {
        List {
            if store.feeds.isEmpty {
                ContentUnavailableView {
                    Label("还没有订阅",
                          systemImage: "dot.radiowaves.up.forward")
                } description: {
                    Text("点右上角 + 添加订阅（名称、备注、链接）。")
                } actions: {
                    Button("添加订阅") { showingAdd = true }
                        .buttonStyle(.glassProminent)
                }
                .listRowSeparator(.hidden)
            } else {
                ForEach(folderGroups, id: \.name) { group in
                Section {
                    ForEach(group.feeds) { feed in
                        NavigationLink {
                            RSSFeedArticlesPage(feed: feed)
                        } label: {
                            RSSFeedRow(
                                feed: feed,
                                unread: store.unreadCount(
                                    feedID: feed.id))
                        }
                        .swipeActions(edge: .trailing,
                                      allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                store.removeFeed(feed)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                            Button {
                                editingFeed = feed
                            } label: {
                                Label("编辑",
                                      systemImage: "pencil")
                            }
                            .tint(.blue)
                        }
                    }
                } header: {
                    if folderGroups.count > 1 || !group.name.isEmpty {
                        Text(group.name.isEmpty ? "未分组" : group.name)
                    }
                }
                }
                Section {
                } footer: {
                    Text("共 \(store.feeds.count) 个订阅 · \(store.unreadCount) 篇未读。左滑可编辑名称/备注/文件夹或删除。")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("RSS 订阅")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .tabBar)
        .background(TabBarVisibilityRestorer())
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu {
                    Button {
                        Task { await store.refreshAll() }
                    } label: {
                        Label("刷新全部",
                              systemImage: "arrow.clockwise")
                    }
                    Button {
                        showingImporter = true
                    } label: {
                        Label("导入 OPML",
                              systemImage: "square.and.arrow.down")
                    }
                    ShareLink(
                        item: OPMLExportFile(
                            data: store.exportOPML()),
                        preview: SharePreview(
                            "Swifth RSS 订阅.opml")) {
                        Label("导出 OPML",
                              systemImage: "square.and.arrow.up")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("订阅菜单")
                Button { showingAdd = true } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("添加订阅")
            }
        }
        .sheet(isPresented: $showingAdd) {
            RSSSubscriptionFormView()
        }
        .sheet(item: $editingFeed) { feed in
            RSSSubscriptionFormView(editing: feed)
        }
        .unifiedToastMessage($message)
        .rssOPMLImporter(
            isPresented: $showingImporter,
            message: $message)
    }
}

/// 添加/编辑订阅表单：名称、备注、链接。
/// 添加时链接可填网页或 Feed 地址（自动探测）；
/// 名称留空用订阅源标题。编辑只改名称/备注。
struct RSSSubscriptionFormView: View {
    var editing: RSSFeedRecord? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var store = RSSStore.shared
    @State private var name = ""
    @State private var note = ""
    @State private var folder = ""
    @State private var link = ""
    @State private var isAdding = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("名称") {
                    TextField("订阅名称（留空用源标题）",
                              text: $name)
                }
                Section("备注") {
                    TextField("备注（可选）", text: $note)
                }
                Section("文件夹") {
                    TextField("文件夹（可选，如 足球/英超）",
                              text: $folder)
                }
                Section {
                    TextField("网页或 RSS/Atom 链接",
                              text: $link)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                        .keyboardType(.URL)
                        .disabled(editing != nil)
                } header: {
                    Text("链接")
                } footer: {
                    Text(editing == nil
                         ? "粘贴网页地址会自动探测订阅源。"
                         : "链接不可改，换源请删除后重新添加。")
                }
                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(editing == nil
                             ? "添加订阅" : "编辑订阅")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isAdding ? "添加中…" : "保存") {
                        Task { await save() }
                    }
                    .disabled(isAdding
                              || (editing == nil
                                  && link.trimmingCharacters(
                                      in: .whitespaces)
                                      .isEmpty))
                }
            }
            .onAppear {
                if let editing {
                    name = editing.title
                    note = editing.note ?? ""
                    folder = editing.folder ?? ""
                    link = editing.urlString
                }
            }
        }
        .unifiedAppearance()
    }

    private func save() async {
        if let editing {
            store.updateFeed(id: editing.id,
                             name: name, note: note,
                             folder: folder)
            dismiss()
            return
        }
        isAdding = true
        defer { isAdding = false }
        do {
            try await store.addSubscription(
                input: link, name: name, note: note,
                folder: folder)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - OPML 导入选择（batch79）

/// OPML 里一条可导入订阅（含所在文件夹）。
struct OPMLImportEntry: Identifiable, Hashable, Sendable {
    var id: String { xmlURL }
    var title: String
    var xmlURL: String
    var htmlURL: String? = nil
    /// 文件夹路径（嵌套以「/」连接），根目录为 nil。
    var folder: String? = nil
}

/// batch81：导入选择页数据载体。sheet(item:) 原子
/// 携带条目呈现，避免 sheet(isPresented:) 内容
/// 捕获到旧的空 entries（真机选择页空白、导入
/// 0 个的根因：条目已解析但 sheet 拿到空数组）。
struct OPMLImportPayload: Identifiable {
    let id = UUID()
    var entries: [OPMLImportEntry]
}

struct OPMLImportResult {
    var added: [String] = []
    var skipped: [String] = []
    var failed: [String] = []
    var summary: String {
        var parts = ["已导入 \(added.count) 个订阅"]
        if !skipped.isEmpty {
            parts.append("跳过已存在 \(skipped.count) 个")
        }
        if !failed.isEmpty {
            parts.append("失败 \(failed.count) 个："
                + failed.joined(separator: "；"))
        }
        return parts.joined(separator: "，")
    }
}

/// 系统 XMLParser 解析 OPML outline 层级。
final class OPMLParser: NSObject, XMLParserDelegate {
    private var entries: [OPMLImportEntry] = []
    private var folderStack: [String] = []
    /// outline 嵌套深度与入栈标记（文件夹才入栈）。
    private var outlineStack: [Bool] = []

    static func parse(_ data: Data) -> [OPMLImportEntry] {
        let delegate = OPMLParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.shouldProcessNamespaces = false
        // batch81：解析中途出错（如属性里未转义的
        // &）不丢弃已收集条目；一条都没收集到时
        // 走正则兜底抽 outline，避免整份 OPML
        // 因一处不规范变成 0 条。
        let parsedOK = parser.parse()
        var collected = delegate.entries
        if !parsedOK || collected.isEmpty {
            // 解析报错时已收集条目可能被实体误读
            // 截断/改写，兜底条数不少于它时用兜底。
            let fallback = fallbackEntries(data)
            if fallback.count >= collected.count {
                collected = fallback
            }
        }
        // 同 xmlUrl 去重保首个。
        var seen = Set<String>()
        return collected.filter {
            seen.insert($0.xmlURL).inserted
        }
    }

    /// batch81 正则兜底：XML 不规范（未转义 &、
    /// 单引号属性等）时按 outline 标签抽
    /// text/title 与 xmlUrl/url/feedUrl 属性，
    /// 实体手动解码。文件夹层级无法可靠还原，
    /// 条目平铺（标题保留），好过 0 条空白。
    private static func fallbackEntries(
        _ data: Data
    ) -> [OPMLImportEntry] {
        guard let text = String(
            data: data, encoding: .utf8)
            ?? String(data: data, encoding: .utf16)
        else { return [] }
        func unescape(_ value: String) -> String {
            value
                .replacingOccurrences(
                    of: "&amp;", with: "&")
                .replacingOccurrences(
                    of: "&quot;", with: "\"")
                .replacingOccurrences(
                    of: "&apos;", with: "'")
                .replacingOccurrences(
                    of: "&lt;", with: "<")
                .replacingOccurrences(
                    of: "&gt;", with: ">")
        }
        func attr(
            _ name: String, in tag: String
        ) -> String? {
            let pattern = name
                + "\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)')"
            guard let regex = try? NSRegularExpression(
                pattern: pattern,
                options: [.caseInsensitive]),
                let match = regex.firstMatch(
                    in: tag,
                    range: NSRange(
                        tag.startIndex..., in: tag))
            else { return nil }
            for group in 1...2 {
                if let range = Range(
                    match.range(at: group), in: tag) {
                    return unescape(String(tag[range]))
                }
            }
            return nil
        }
        var result: [OPMLImportEntry] = []
        let tagPattern = "<outline\\b[^>]*>"
        guard let tagRegex = try? NSRegularExpression(
            pattern: tagPattern,
            options: [.caseInsensitive])
        else { return [] }
        let nsText = text as NSString
        for match in tagRegex.matches(
            in: text,
            range: NSRange(location: 0,
                           length: nsText.length)) {
            let tag = nsText.substring(with: match.range)
            guard let xmlURL = (attr("xmlUrl", in: tag)
                ?? attr("feedUrl", in: tag)
                ?? attr("url", in: tag))?
                .trimmingCharacters(
                    in: .whitespacesAndNewlines),
                !xmlURL.isEmpty,
                xmlURL.lowercased().hasPrefix("http")
            else { continue }
            let title = (attr("title", in: tag)
                ?? attr("text", in: tag) ?? "")
                .trimmingCharacters(
                    in: .whitespacesAndNewlines)
            result.append(OPMLImportEntry(
                title: title.isEmpty ? xmlURL : title,
                xmlURL: xmlURL,
                htmlURL: attr("htmlUrl", in: tag)))
        }
        return result
    }

    func parser(
        _ parser: XMLParser, didStartElement elementName: String,
        namespaceURI: String?, qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        guard elementName.lowercased() == "outline" else {
            return
        }
        // 属性名大小写不一（xmlUrl/htmlUrl），统一小写查。
        var attrs: [String: String] = [:]
        for (key, value) in attributeDict {
            attrs[key.lowercased()] = value
        }
        let title = (attrs["title"] ?? attrs["text"] ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let xmlURL = attrs["xmlurl"]?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !xmlURL.isEmpty {
            entries.append(OPMLImportEntry(
                title: title.isEmpty ? xmlURL : title,
                xmlURL: xmlURL,
                htmlURL: attrs["htmlurl"],
                folder: folderStack.isEmpty
                    ? nil : folderStack.joined(separator: "/")))
            outlineStack.append(false)
        } else {
            folderStack.append(
                title.isEmpty ? "未命名文件夹" : title)
            outlineStack.append(true)
        }
    }

    func parser(
        _ parser: XMLParser, didEndElement elementName: String,
        namespaceURI: String?, qualifiedName qName: String?
    ) {
        guard elementName.lowercased() == "outline",
              let wasFolder = outlineStack.popLast()
        else { return }
        if wasFolder, !folderStack.isEmpty {
            folderStack.removeLast()
        }
    }
}

extension View {
    /// OPML 导入统一入口：文件选择（.opml 可选）→
    /// 解析 → 选择页勾选 → 导入。RSS 页与订阅管理共用。
    func rssOPMLImporter(
        isPresented: Binding<Bool>,
        message: Binding<String?>
    ) -> some View {
        modifier(RSSOPMLImporterModifier(
            isPresented: isPresented, message: message))
    }
}

private struct RSSOPMLImporterModifier: ViewModifier {
    @Binding var isPresented: Bool
    @Binding var message: String?
    @State private var payload: OPMLImportPayload?

    func body(content: Content) -> some View {
        content
            // batch80：真机 football.opml 在 SwiftUI
            // fileImporter 里亮着却点选不了（导入型
            // UTType org.opml.opml 与文件提供方给的
            // 类型对不上时系统只高亮不回调），且
            // fileImporter 关闭与选择 sheet 同帧呈现
            // 有竞态。改系统 UIDocumentPicker 原生
            // 选择器（asCopy 复制到沙盒），类型放宽
            // .item 保证任何文件可点，回调里按扩展名
            // + 内容解析双校验；选择页等选择器完全
            // 关闭后再弹。
            .fullScreenCover(isPresented: $isPresented) {
                RSSOPMLDocumentPicker { url in
                    isPresented = false
                    guard let url else { return }
                    handlePicked(url)
                }
                .ignoresSafeArea()
            }
            // batch81：sheet(item:) 携带条目原子呈现，
            // 不再用 isPresented + 独立 entries 状态
            // （真机出现选择页空白、导入 0 个）。
            .sheet(item: $payload) { payload in
                OPMLImportSelectionView(
                    entries: payload.entries) { result in
                    message = result.summary
                }
            }
    }

    private func handlePicked(_ url: URL) {
        let ext = url.pathExtension.lowercased()
        guard ["opml", "xml", "txt"].contains(ext) else {
            message = "请选择 .opml 文件（当前是 .\(ext)）"
            return
        }
        let accessed =
            url.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                url.stopAccessingSecurityScopedResource()
            }
        }
        guard let data = try? Data(contentsOf: url)
        else {
            message = "无法读取该文件"
            return
        }
        let parsed = RSSFetcher.parseOPML(data)
        if parsed.isEmpty {
            message = "该文件没有可导入的订阅（无 xmlUrl）"
        } else {
            // 等 document picker 关闭动画结束再弹
            // 选择页，避免两层呈现竞态吞掉 sheet；
            // 条目随 payload 一起交给 sheet。
            DispatchQueue.main.asyncAfter(
                deadline: .now() + 0.45
            ) {
                payload = OPMLImportPayload(
                    entries: parsed)
            }
        }
    }
}

/// batch80：系统文件选择器（UIDocumentPickerViewController，
/// 原生组件）。asCopy=true 把文件复制进沙盒，
/// 回调 URL 可直接读，不依赖安全作用域书签。
private struct RSSOPMLDocumentPicker:
    UIViewControllerRepresentable
{
    var onPick: (URL?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }

    func makeUIViewController(context: Context)
        -> UIDocumentPickerViewController
    {
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: [.item],
            asCopy: true)
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        return picker
    }

    func updateUIViewController(
        _ controller: UIDocumentPickerViewController,
        context: Context
    ) {}

    final class Coordinator: NSObject,
        UIDocumentPickerDelegate
    {
        var onPick: (URL?) -> Void
        init(onPick: @escaping (URL?) -> Void) {
            self.onPick = onPick
        }
        func documentPicker(
            _ controller: UIDocumentPickerViewController,
            didPickDocumentsAt urls: [URL]
        ) {
            onPick(urls.first)
        }
        func documentPickerWasCancelled(
            _ controller: UIDocumentPickerViewController
        ) {
            onPick(nil)
        }
    }
}

/// 导入选择页：按文件夹分组，每组可整组勾选，
/// 每条可单独勾选；已订阅的标注并默认不勾。
struct OPMLImportSelectionView: View {
    let entries: [OPMLImportEntry]
    var onFinish: (OPMLImportResult) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var store = RSSStore.shared
    @State private var selected: Set<String> = []
    @State private var isImporting = false

    private var groups:
        [(name: String, items: [OPMLImportEntry])]
    {
        let grouped = Dictionary(grouping: entries) {
            $0.folder ?? ""
        }
        return grouped.keys
            .sorted { ($0.isEmpty ? 1 : 0, $0)
                < ($1.isEmpty ? 1 : 0, $1) }
            .map { (name: $0, items: grouped[$0] ?? []) }
    }

    private func isSubscribed(_ entry: OPMLImportEntry) -> Bool {
        store.feeds.contains { $0.urlString == entry.xmlURL }
    }

    var body: some View {
        NavigationStack {
            List {
                if entries.isEmpty {
                    ContentUnavailableView {
                        Label("没有可导入的订阅",
                              systemImage:
                                "tray")
                    } description: {
                        Text("该 OPML 文件未解析出订阅条目。")
                    }
                    .listRowSeparator(.hidden)
                }
                ForEach(groups, id: \.name) { group in
                    Section {
                        ForEach(group.items) { entry in
                            row(entry)
                        }
                    } header: {
                        HStack {
                            Text(group.name.isEmpty
                                 ? "未分组" : group.name)
                            Spacer()
                            Button(
                                group.items.allSatisfy {
                                    selected.contains($0.id)
                                        || isSubscribed($0)
                                } ? "取消整组" : "全选整组"
                            ) {
                                toggleGroup(group.items)
                            }
                            .font(.caption)
                            .textCase(nil)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("选择要导入的订阅")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .disabled(isImporting)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("全选") {
                        selected = Set(entries
                            .filter { !isSubscribed($0) }
                            .map(\.id))
                    }
                    .disabled(isImporting)
                    Button(isImporting
                           ? "导入中…"
                           : "导入 \(selected.count) 个") {
                        Task { await runImport() }
                    }
                    .disabled(selected.isEmpty || isImporting)
                }
            }
            .onAppear {
                if selected.isEmpty {
                    selected = Set(entries
                        .filter { !isSubscribed($0) }
                        .map(\.id))
                }
            }
        }
        .unifiedAppearance()
    }

    private func row(_ entry: OPMLImportEntry) -> some View {
        let subscribed = isSubscribed(entry)
        return Button {
            if selected.contains(entry.id) {
                selected.remove(entry.id)
            } else {
                selected.insert(entry.id)
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: subscribed
                      ? "checkmark.circle.fill"
                      : selected.contains(entry.id)
                      ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(subscribed
                                     ? Color.secondary
                                     : Color.unifiedAccent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.title)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(subscribed
                         ? "已订阅 · \(entry.xmlURL)"
                         : entry.xmlURL)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(subscribed || isImporting)
    }

    private func toggleGroup(_ items: [OPMLImportEntry]) {
        let selectable = items.filter { !isSubscribed($0) }
        if selectable.allSatisfy({ selected.contains($0.id) }) {
            selectable.forEach { selected.remove($0.id) }
        } else {
            selectable.forEach { selected.insert($0.id) }
        }
    }

    private func runImport() async {
        isImporting = true
        defer { isImporting = false }
        let chosen = entries.filter {
            selected.contains($0.id)
        }
        let result = await store.importEntries(chosen)
        onFinish(result)
        dismiss()
    }
}

/// OPML 导出文件（ShareLink Transferable）。
struct OPMLExportFile: Transferable {
    let data: Data
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .opml) { file in
            file.data
        }
        .suggestedFileName("Swifth-RSS.opml")
    }
}
