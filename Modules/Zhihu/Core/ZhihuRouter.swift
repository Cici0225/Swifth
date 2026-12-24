import Foundation

// Swifth 知乎 Core 迁入（batch10）：源 Core/Router.swift 改写。
// 只保留链接解析（FeedParser ComponentCard / FeedTarget.route 依赖）；
// Router 导航栈、safariURL、scrollToTop 属壳层统一导航，不迁入模块。
// VideoPlayback 播放属统一图片/媒体层，不迁；视频只保留标识与内部链接。

struct ZhihuVideoTarget: Hashable, Sendable {
    var videoID: String
    var contentID: String
    var contentType: String

    /// 正文模板内部链接：zhihupp://video/<id>?content_id=…&content_type=…
    var internalURL: String {
        "zhihupp://video/\(videoID)?content_id=\(contentID)&content_type=\(contentType)"
    }
}

enum ZhihuRoute: Hashable, Sendable {
    case answer(String)
    case article(String)
    case question(String)
    case pin(String)
    case people(String)
    case video(ZhihuVideoTarget)
    case web(URL)
}

/// 把知乎链接解析为内容标识，对应 Android 版 `resolveContent`（源 Router.swift LinkResolver 原样保留解析分支）。
enum ZhihuLinkResolver {
    static let internalScheme = "zhihupp"

    static func route(for url: URL) -> ZhihuRoute? {
        if url.scheme == internalScheme {
            return internalRoute(url)
        }
        guard let host = url.host?.lowercased() else { return nil }

        // 站外跳转中转：https://link.zhihu.com/?target=xxx
        if host == "link.zhihu.com",
           let target = URLComponents(url: url, resolvingAgainstBaseURL: false)?
               .queryItems?.first(where: { $0.name == "target" })?.value,
           let targetURL = URL(string: target) {
            return route(for: targetURL) ?? .web(targetURL)
        }

        // batch11：点边界判定，evilzhihu.com 不算知乎域。
        guard host == "zhihu.com" || host.hasSuffix(".zhihu.com") else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)

        if host == "zhuanlan.zhihu.com", parts.count >= 2, parts[0] == "p" {
            return .article(parts[1])
        }
        if host == "api.zhihu.com" || host == "www.zhihu.com" || host == "zhihu.com" {
            let normalized = parts.first == "api" ? Array(parts.drop(while: { $0 != "answers" && $0 != "articles" && $0 != "questions" && $0 != "pins" && $0 != "people" && $0 != "members" })) : parts
            guard let first = normalized.first else { return nil }
            switch first {
            case "question", "questions":
                if normalized.count >= 4, normalized[2] == "answer" || normalized[2] == "answers" {
                    return .answer(normalized[3])
                }
                if normalized.count >= 2 { return .question(normalized[1]) }
            case "answer", "answers":
                if normalized.count >= 2 { return .answer(normalized[1]) }
            case "article", "articles", "p":
                if normalized.count >= 2 { return .article(normalized[1]) }
            case "pin", "pins":
                if normalized.count >= 2 { return .pin(normalized[1]) }
            case "people", "member", "members", "org":
                if normalized.count >= 2 { return .people(normalized[1]) }
            case "video":
                if normalized.count >= 2 { return .video(ZhihuVideoTarget(videoID: normalized[1], contentID: "0", contentType: "answer")) }
            default:
                break
            }
        }
        return nil
    }

    private static func internalRoute(_ url: URL) -> ZhihuRoute? {
        guard let host = url.host else { return nil }
        let value = url.path.split(separator: "/").first.map(String.init) ?? ""
        switch host {
        case "video":
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            func item(_ name: String) -> String? { query.first { $0.name == name }?.value }
            return .video(ZhihuVideoTarget(videoID: value, contentID: item("content_id") ?? "0", contentType: item("content_type") ?? "answer"))
        case "question": return .question(value)
        case "people": return .people(value)
        case "answer": return .answer(value)
        case "article": return .article(value)
        default: return nil
        }
    }
}
