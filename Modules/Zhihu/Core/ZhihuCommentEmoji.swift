import Foundation

// Swifth 知乎 Core 迁入（batch10）：源 Core/CommentEmoji.swift 改写。
// 只迁表情映射表加载（支撑）；SwiftUI Text 渲染属统一评论层，不进模块。
// 映射表与 56 张 PNG 按 PLAN §1.2 平铺 App 包根（fetch-assets 拉取、PNG 不入仓），
// 故从 Bundle.main 读取；资源未就位时如实返回空映射，占位符保持原文。

public enum ZhihuCommentEmoji {
    private static let mapping: [String: String] = {
        guard let url = Bundle.main.url(forResource: "emoji_mapping", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let mapping = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return mapping
    }()

    /// `[赞同]` 占位符对应的表情图片文件名（包根平铺），未收录返回 nil。
    public static func fileName(for placeholder: String) -> String? {
        mapping[placeholder]
    }

    public static var isLoaded: Bool { !mapping.isEmpty }
}
