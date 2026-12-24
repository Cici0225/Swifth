import Foundation
import Observation

// Swifth 知乎 Core 迁入（batch10）：源 Cici0225/Swift@42a7462 Modules/Zhihu/ZhihuPlusPlus，
// 逐文件核对后改写（内部类型加 Zhihu 前缀防模块内撞名、Swift 6 隔离）；发布不迁。
/// 本机阅读记录的一条。
struct ZhihuHistoryEntry: Codable, Hashable, Identifiable {
    var kind: String
    var contentID: String
    var title: String
    var excerpt: String
    var authorName: String?
    var avatarURL: URL?
    var readAt: Date

    var id: String { "\(kind):\(contentID)" }

    var contentKind: ZhihuContentKind { ZhihuContentKind(rawValue: kind) ?? .unknown }

    var route: ZhihuRoute? {
        switch contentKind {
        case .answer: return .answer(contentID)
        case .article: return .article(contentID)
        case .pin: return .pin(contentID)
        case .question: return .question(contentID)
        case .zvideo: return .zvideo(contentID)
        default: return nil
        }
    }
}

/// 本机阅读历史，对应 Android 版的本地历史。只存在本机，不上报知乎；
/// 同一内容再次阅读时移到最前，最多保留 1000 条。
@MainActor
@Observable
final class ZhihuReadingHistory {
    static let shared = ZhihuReadingHistory()

    private(set) var entries: [ZhihuHistoryEntry] = []
    @ObservationIgnored private let fileURL: URL
    @ObservationIgnored private let limit = 1000
    /// batch12：写盘串行链。旧写法每次 save 起 detached Task，
    /// 乱序完成会旧覆盖新、clear 后旧快照复活。
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    private init() {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("zhihu-reading-history.json")
        if let data = try? Data(contentsOf: fileURL) {
            if let saved = try? JSONDecoder().decode([ZhihuHistoryEntry].self, from: data) {
                entries = saved
            } else if !data.isEmpty {
                // batch12：解码失败先把原文件挪到 .bak 留证，
                // 不让下一次 record 直接覆盖把历史全丢。
                let backup = fileURL.appendingPathExtension("bak")
                try? FileManager.default.removeItem(at: backup)
                try? FileManager.default.moveItem(at: fileURL, to: backup)
            }
        }
    }

    func record(_ detail: ZhihuContentDetail) {
        let text = ZhihuHTML.plainText(detail.html)
        record(ZhihuHistoryEntry(
            kind: detail.kind.rawValue,
            contentID: detail.id,
            title: detail.title,
            excerpt: String(text.prefix(100)),
            authorName: detail.author?.name,
            avatarURL: detail.author?.avatarURL,
            readAt: Date()
        ))
    }

    func record(_ pin: ZhihuPinDetail) {
        let text = ZhihuHTML.plainText(pin.html)
        record(ZhihuHistoryEntry(
            kind: ZhihuContentKind.pin.rawValue,
            contentID: pin.id,
            title: "想法",
            excerpt: String(text.prefix(100)),
            authorName: pin.author?.name,
            avatarURL: pin.author?.avatarURL,
            readAt: Date()
        ))
    }

    private func record(_ entry: ZhihuHistoryEntry) {
        guard !entry.contentID.isEmpty else { return }
        // 连续阅读时同一条反复触发，1 分钟内只刷新一次时间，避免频繁写盘。
        if let first = entries.first, first.id == entry.id, Date().timeIntervalSince(first.readAt) < 60 { return }
        entries.removeAll { $0.id == entry.id }
        entries.insert(entry, at: 0)
        if entries.count > limit { entries.removeLast(entries.count - limit) }
        save()
    }

    func remove(_ entry: ZhihuHistoryEntry) {
        entries.removeAll { $0.id == entry.id }
        save()
    }

    // batch14：按边界 id 删除（UI 只持有 DTO，不接触内部类型）。
    func remove(id: String) {
        entries.removeAll { $0.id == id }
        save()
    }

    /// batch14：问题 / zvideo 详情也进本机历史（旧只记
    /// 回答/文章/想法，问题与视频读过后历史里找不到）。
    func record(kind: ZhihuContentKind, contentID: String, title: String,
                excerpt: String, authorName: String?, avatarURL: URL?) {
        record(ZhihuHistoryEntry(
            kind: kind.rawValue, contentID: contentID, title: title,
            excerpt: String(excerpt.prefix(100)),
            authorName: authorName, avatarURL: avatarURL, readAt: Date()))
    }

    func clear() {
        entries = []
        save()
    }

    private func save() {
        let snapshot = entries
        let url = fileURL
        let previous = saveTask
        // 串行链：后一次写等前一次完成，落盘顺序与触发顺序
        // 一致，clear 的空快照不会被更早的旧快照盖回。
        saveTask = Task.detached(priority: .utility) {
            await previous?.value
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(
                    to: url,
                    options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            }
        }
    }
}
// batch14：在线历史已迁入（Models/ZhihuOnlineHistoryRecord +
// ZhihuAPI.onlineHistoryURL/deleteOnlineHistory，账号功能抛错口径见协议）。
