import Foundation
import UIKit

// batch31（阶段1补充2）：账号信息本地持久缓存。昵称+头像
// 打开应用无重载直接显示，后台静默校验后回写；校验发现
// 未登录/登出即清对应平台缓存，不冒充登录态。头像图片
// 本体落盘（不只存 URL），冷启首帧即显。

enum UnifiedAccountCache {
    private static var directory: URL? {
        FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask)
            .first?.appendingPathComponent("account-cache")
    }

    private static var indexURL: URL? {
        directory?.appendingPathComponent("accounts.json")
    }

    private static func avatarURL(_ platform: UnifiedPlatform) -> URL? {
        directory?.appendingPathComponent("avatar-\(platform.rawValue).img")
    }

    /// 同步读缓存（我的页首帧用，不等网络）。
    static func load() -> [UnifiedPlatform: UnifiedAuthor] {
        guard let indexURL,
              let data = try? Data(contentsOf: indexURL),
              let decoded = try? JSONDecoder().decode(
                  [String: UnifiedAuthor].self, from: data)
        else { return [:] }
        var result: [UnifiedPlatform: UnifiedAuthor] = [:]
        for platform in UnifiedPlatform.socialCases {
            if let author = decoded[platform.rawValue] {
                result[platform] = author
            }
        }
        return result
    }

    static func avatarImage(_ platform: UnifiedPlatform) -> UIImage? {
        guard let url = avatarURL(platform),
              let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    /// 静默校验后回写：authors 为当前真登录态全集，
    /// 缺席平台即未登录，清其缓存与头像文件。
    static func save(_ authors: [UnifiedPlatform: UnifiedAuthor]) {
        guard let directory, let indexURL else { return }
        try? FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true)
        var encoded: [String: UnifiedAuthor] = [:]
        for (platform, author) in authors {
            encoded[platform.rawValue] = author
        }
        if let data = try? JSONEncoder().encode(encoded) {
            try? data.write(to: indexURL, options: .atomic)
        }
        for platform in UnifiedPlatform.socialCases
        where authors[platform] == nil {
            if let url = avatarURL(platform) {
                try? FileManager.default.removeItem(at: url)
            }
        }
        // 头像本体后台落盘，下次冷启首帧直显。
        for (platform, author) in authors {
            guard let remote = author.avatarURL,
                  let file = avatarURL(platform) else { continue }
            Task.detached(priority: .utility) {
                if let (data, _) = try? await URLSession.shared
                    .data(from: remote), UIImage(data: data) != nil {
                    try? data.write(to: file, options: .atomic)
                }
            }
        }
    }

    static func clear(_ platform: UnifiedPlatform) {
        var authors = load()
        authors[platform] = nil
        save(authors)
    }
}
