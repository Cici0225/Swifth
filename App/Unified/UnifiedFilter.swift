import Foundation

// 筛选类唯一实现：内容过滤/屏蔽一套规则与存储键，四平台共用。
// 对照 Swift/App/UnifiedFilter.swift。

struct UnifiedFilterRules: Codable, Sendable, Equatable {
    var blockedKeywords: [String] = []
    var blockedAuthorIDs: [String] = []   // "平台:作者ID"
    var hideSensitiveMedia: Bool = true
    var enabledSearchPlatforms: [UnifiedPlatform] = [.weibo, .tieba, .zhihu]

    func allows(_ post: UnifiedPost) -> Bool {
        if blockedAuthorIDs.contains("\(post.id.platform.rawValue):\(post.author.id)") {
            return false
        }
        let text = (post.title ?? "") + post.body.plainText
        return !blockedKeywords.contains { !$0.isEmpty && text.contains($0) }
    }

    func apply(to posts: [UnifiedPost]) -> [UnifiedPost] {
        posts.filter(allows)
    }
}

enum UnifiedFilterStore {
    private static let key = "swifth.unifiedFilterRules"
    static func load() -> UnifiedFilterRules {
        guard let data = UserDefaults.standard.data(forKey: key),
              let rules = try? JSONDecoder().decode(UnifiedFilterRules.self, from: data)
        else { return UnifiedFilterRules() }
        return rules
    }
    static func save(_ rules: UnifiedFilterRules) {
        if let data = try? JSONEncoder().encode(rules) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
