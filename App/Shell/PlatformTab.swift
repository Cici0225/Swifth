import Foundation

// 平台入口定义：对照 Swift/App/PlatformTab.swift。
// 聚合混排只含微博/贴吧/知乎，X 独立入口；无发布入口。

enum PlatformTab: String, CaseIterable, Hashable, Sendable {
    case aggregate = "聚合"
    case weibo = "微博"
    case tieba = "贴吧"
    case zhihu = "知乎"
    case x = "X"

    var platform: UnifiedPlatform? {
        switch self {
        case .aggregate: return nil
        case .weibo: return .weibo
        case .tieba: return .tieba
        case .zhihu: return .zhihu
        case .x: return .x
        }
    }
}


extension PlatformTab {
    /// batch40（反馈8）：桌面上下文菜单图标（聚合用
    /// 现聚合钮同图标；平台用系统符号）。
    var shortcutSystemImage: String {
        switch self {
        case .aggregate: return "square.grid.2x2"
        case .weibo: return "at"
        case .tieba: return "bubble.left.and.bubble.right"
        case .zhihu: return "questionmark.bubble"
        case .x: return "xmark"
        }
    }

    var shortcutType: String { "come.swifth.com.tab.\(rawValue)" }

    static func fromShortcutType(_ type: String) -> PlatformTab? {
        allCases.first { $0.shortcutType == type }
    }
}

/// 桌面菜单待处理跳转：冷启/热启统一落 UserDefaults
/// + 通知，壳层与首页消费后清除。
enum ShortcutRouter {
    static let pendingKey = "shortcut.pendingTab"
    static let notification = Notification.Name("SwifthShortcutTab")

    static func handle(type: String) {
        guard let tab = PlatformTab.fromShortcutType(type),
              tab != .x else { return }
        UserDefaults.standard.set(tab.rawValue, forKey: pendingKey)
        NotificationCenter.default.post(name: notification, object: nil)
    }

    static func consume() -> PlatformTab? {
        guard let raw = UserDefaults.standard.string(forKey: pendingKey),
              let tab = PlatformTab(rawValue: raw) else { return nil }
        UserDefaults.standard.removeObject(forKey: pendingKey)
        return tab
    }
}
