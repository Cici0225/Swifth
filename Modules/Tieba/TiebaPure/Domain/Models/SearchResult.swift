// Swifth batch12 贴吧模型补齐（见 batch12/tieba/NOTES.md）
// 源：Cici0225/Swift@42a74621405093febe9c33c32362ae5981329c7c Modules/Tieba/TiebaPure/Domain/Models/SearchResult.swift
// 原样迁入，未手改逻辑；发布/签到/消息模型不带。

import Foundation

struct SearchResultsPage: Equatable, Sendable {
    var results: [SearchResult]
    var currentPage: Int
    var hasMore: Bool
}

struct SearchResult: Identifiable, Equatable, Sendable {
    var threadID: Int64
    var postID: UInt64?
    var forumID: Int64?
    var forumName: String
    var forumAvatarURL: URL?
    var title: String
    var content: String
    var author: UserSummary
    var createdAt: Date?
    var replyCount: Int
    var likeCount: Int
    var shareCount: Int
    var blocks: [ContentBlock]
    var isReplyMatch: Bool

    var id: String {
        "\(threadID)-\(postID ?? 0)"
    }

    var threadSummary: ThreadSummary {
        var summaryBlocks: [ContentBlock] = []
        let trimmedContent = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedContent.isEmpty == false {
            summaryBlocks.append(.text(trimmedContent))
        }
        summaryBlocks.append(contentsOf: blocks)

        return ThreadSummary(
            id: threadID,
            forumID: forumID,
            title: title,
            author: author,
            forumName: forumName,
            forumAvatarURL: forumAvatarURL,
            replyCount: replyCount,
            viewCount: 0,
            likeCount: likeCount,
            createdAt: createdAt,
            lastReplyAt: createdAt,
            blocks: summaryBlocks,
            hasVideo: blocks.contains { block in
                if case .video = block { return true }
                return false
            }
        )
    }
}
