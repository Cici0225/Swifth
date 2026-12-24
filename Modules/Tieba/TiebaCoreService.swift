import Foundation

// 贴吧核心链路服务协议（批次2）：账号登录态 / 吧列表 / 帖子列表 /
// 详情 / 评论（含楼中楼）/ 搜索。无发布接口（发帖/回帖/草稿已砍），
// 无签到/消息/社交（延后，台账登记）。
// 实现由 TiebaLiveCoreService（batch14 路A）提供：TiebaPure Core
// 真实现映射层，内部模型不出模块。
// batch14：UnavailableTiebaCoreService 下线删除（Provider 改构造
// 注入 Live）；TiebaAccountHost 删除（D-01：账号真相源只留
// AccountStore，引擎内存投影，禁止双写）。
// batch12 签名落地（E-03/E-04，见 NOTES.md）：subposts 带 forumID?、
// setThreadLiked/setThreadCollected 带 firstPostID、
// setFollowingAuthor 保持 portrait、followingForumsThreads 抛
// unsupported 隐藏（Core 无对应接口，推荐砍 following，aggregate
// 推荐流覆盖信息流）。

public protocol TiebaCoreService: Sendable {
    func accountSummary() async -> TiebaAccountSummary
    func validateLogin() async throws -> TiebaAccountSummary
    func logout() async throws

    func followedForums() async throws -> [TiebaForumSummary]
    func forumThreads(forumID: Int64, forumName: String, cursor: String?) async throws -> TiebaPage<TiebaThreadSummary>
    func aggregateThreads(cursor: String?) async throws -> TiebaPage<TiebaThreadSummary>
    /// batch12（E-04）：Core 无对应接口，实现一律抛
    /// TiebaError.unsupported，统一层隐藏 following 模式；保留签名
    /// 仅为协议稳定，禁止扇出编造分页语义。
    func followingForumsThreads(cursor: String?) async throws -> TiebaPage<TiebaThreadSummary>

    func threadDetail(threadID: Int64) async throws -> TiebaThreadDetail
    func threadPosts(threadID: Int64, cursor: String?) async throws -> TiebaPage<TiebaPost>
    /// forumID 可空带入（详情页从 summary.forumID 传）；为 nil 时
    /// 实现层先 threadPage 取 forum.id 再调 Core subposts（多一次
    /// 请求，仅缺失时），禁止传 0 编造。
    func subposts(threadID: Int64, forumID: Int64?, postID: Int64, cursor: String?) async throws -> TiebaPage<TiebaPost>

    func searchThreads(keyword: String, cursor: String?) async throws -> TiebaPage<TiebaThreadSummary>

    // 写操作仅用户点击触发；无接口如实抛 unsupported，不编造。
    /// firstPostID 为主楼 id（summary.firstPostID / firstPost.id）；
    /// Core setPostLiked 对 postID 有 >0 守卫、收藏标记楼层亦需真值，
    /// 缺失时调用方禁用按钮或先取详情，禁止传 0。objectType=.thread
    /// 在实现层写死，不外露 Core 枚举。
    func setThreadLiked(threadID: Int64, firstPostID: Int64, liked: Bool) async throws
    func setThreadCollected(threadID: Int64, firstPostID: Int64, collected: Bool) async throws
    func setFollowingAuthor(portrait: String, following: Bool) async throws
}
