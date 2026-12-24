// Swifth batch12 贴吧模型补齐（见 batch12/tieba/NOTES.md）
// 源：Cici0225/Swift@42a74621405093febe9c33c32362ae5981329c7c Modules/Tieba/TiebaPure/Domain/Models/Forum.swift
// 原样迁入，未手改逻辑；发布/签到/消息模型不带。

import Foundation

struct Forum: Identifiable, Equatable, Codable, Sendable {
    var id: Int64
    var name: String
    var displayName: String
    var avatarURL: URL?
    var memberCount: Int
    var threadCount: Int
}
