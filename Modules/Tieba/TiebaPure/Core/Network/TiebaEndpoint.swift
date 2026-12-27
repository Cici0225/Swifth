// Swifth batch10 Core 迁入（部分，GitHub 429 中断，见 tieba-verify.md）
// 源：Cici0225/Swift@42a74621405093febe9c33c32362ae5981329c7c Modules/Tieba/TiebaPure/Core/Network/TiebaEndpoint.swift
// 发布/签到/消息相关声明已剥离；统一层未动。

import Foundation

enum TiebaEndpoint {
    static let base = URL(string: "https://tieba.baidu.com")!
    static let appBase = URL(string: "https://c.tieba.baidu.com")!
    static let protobufBase = URL(string: "https://tiebac.baidu.com")!
    static let socialBase = URL(string: "https://tiebac.baidu.com")!

    case login
    case initNickname
    case webMyInfo
    case followedForums
    case forumPageForm
    case personalized
    case frsPage
    case pbPage
    case pbFloor
    case searchThread
    case searchUser
    case userProfile
    case userThreads
    case modifyProfile
    case deleteOwnThread
    case followUser
    case unfollowUser
    case followedUsers
    case followers
    case resolveForumID
    case forumMembership
    case followForum
    case unfollowForum
    case threadStoreList
    case addThreadStore
    case removeThreadStore
    case agreePost
    case signAdd
    /// batch59（反馈8）：拉黑/取消拉黑用户。个人黑名单
    /// 端点无公开文档，路径由调用方防御式多候选传入。
    case userBlock(path: String)

    var url: URL {
        switch self {
        case .login:
            return Self.appBase.appending(path: "/c/s/login")
        case .initNickname:
            return Self.appBase.appending(path: "/c/s/initNickname")
        case .webMyInfo:
            return Self.base.appending(path: "/mo/q/newmoindex")
        case .followedForums:
            return Self.appBase.appending(path: "/c/f/forum/getforumlist")
        case .forumPageForm:
            return Self.appBase.appending(path: "/c/f/frs/page")
        case .personalized:
            return Self.base
                .appending(path: "/c/f/excellent/personalized")
                .appending(queryItems: [.init(name: "cmd", value: "309264")])
        case .frsPage:
            return Self.base
                .appending(path: "/c/f/frs/page")
                .appending(queryItems: [.init(name: "cmd", value: "301001")])
        case .pbPage:
            return Self.base
                .appending(path: "/c/f/pb/page")
                .appending(queryItems: [
                    .init(name: "cmd", value: "302001"),
                    .init(name: "format", value: "protobuf")
                ])
        case .pbFloor:
            return Self.base
                .appending(path: "/c/f/pb/floor")
                .appending(queryItems: [
                    .init(name: "cmd", value: "302002"),
                    .init(name: "format", value: "protobuf")
                ])
        case .searchThread:
            return Self.base.appending(path: "/mo/q/search/thread")
        case .searchUser:
            return Self.base.appending(path: "/mo/q/search/user")
        case .userProfile:
            return Self.protobufBase
                .appending(path: "/c/u/user/profile")
                .appending(queryItems: [
                    .init(name: "cmd", value: "303012"),
                    .init(name: "format", value: "protobuf")
                ])
        case .userThreads:
            return Self.protobufBase
                .appending(path: "/c/u/feed/userpost")
                .appending(queryItems: [
                    .init(name: "cmd", value: "303002"),
                    .init(name: "format", value: "protobuf")
                ])
        case .modifyProfile:
            return Self.socialBase.appending(path: "/c/c/profile/modify")
        case .deleteOwnThread:
            return Self.appBase.appending(path: "/c/c/bawu/delthread")
        case .followUser:
            return Self.socialBase.appending(path: "/c/c/user/follow")
        case .unfollowUser:
            return Self.socialBase.appending(path: "/c/c/user/unfollow")
        case .followedUsers:
            return Self.socialBase.appending(path: "/c/u/follow/followList")
        case .followers:
            return Self.socialBase.appending(path: "/c/u/fans/page")
        case .resolveForumID:
            // The www host answers this path with a 301 down to plain http,
            // which the client refuses to follow; the app host serves the same
            // JSON over https.
            return Self.appBase.appending(path: "/f/commit/share/fnameShareApi")
        case .forumMembership:
            return Self.socialBase.appending(path: "/c/f/forum/getUserForumLevelInfo")
        case .followForum:
            return Self.socialBase.appending(path: "/c/c/forum/like")
        case .unfollowForum:
            return Self.socialBase.appending(path: "/c/c/forum/unfavolike")
        case .threadStoreList:
            return Self.appBase.appending(path: "/c/u/feed/threadStoreList")
        case .addThreadStore:
            return Self.appBase.appending(path: "/c/c/post/addstore")
        case .removeThreadStore:
            return Self.appBase.appending(path: "/c/c/post/rmstore")
        case .agreePost:
            return Self.socialBase.appending(path: "/c/c/agree/opAgree")
        case .signAdd:
            // batch31（阶段1）：一键签到网页端点。
            return Self.base.appending(path: "/sign/add")
        case .userBlock(let path):
            return Self.socialBase.appending(path: path)
        }
    }
}
