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
