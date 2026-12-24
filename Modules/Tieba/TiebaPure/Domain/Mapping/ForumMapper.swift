// Swifth batch11-live 贴吧续取（见 TIEBA-STATUS.md）
// 源：Cici0225/Swift@42a74621405093febe9c33c32362ae5981329c7c Modules/Tieba/TiebaPure/Domain/Mapping/ForumMapper.swift
// 原样迁入，未手改逻辑；发布/签到/消息残留核查见 TIEBA-STATUS.md。

import Foundation

enum ForumMapper {
    static func fromFollowedForum(_ dto: FollowedForumsDTO.ForumDTO) -> Forum {
        Forum(
            id: dto.id,
            name: dto.name,
            displayName: dto.name,
            avatarURL: TiebaURL.make(dto.avatar),
            memberCount: 0,
            threadCount: 0
        )
    }

    static func fromProto(_ proto: Tieba_SimpleForum) -> Forum {
        Forum(
            id: proto.id,
            name: proto.name,
            displayName: proto.name,
            avatarURL: TiebaURL.make(proto.avatar),
            memberCount: Int(proto.memberNum),
            threadCount: Int(proto.postNum)
        )
    }
}
