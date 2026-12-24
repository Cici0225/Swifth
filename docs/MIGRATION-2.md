# 批次2台账：贴吧模块迁移（核心链路优先）

基线：`Cici0225/Swift` main ref `ee2f6b345dae413b65a56ae1b5ab3ed0cc174de0`，
`Modules/Tieba/TiebaPure` 实测 155 文件 / 2,640,113 B（App 5/Core 69/
Domain 39/Features 38/Resources 4），加 `TiebaEntry.swift`（2256 行）
与 `App/TiebaUnifiedPages.swift`（48 行）。

> 限流说明：盘点与 Entry 全文核对完成；Core 字段级逐文件读时 GitHub
> 返回 429，按规则停止该 provider 请求。故本批次先落模块边界模型、
> 核心服务协议、账号宿主与统一层收编页（引用闭环），TiebaPure 内部
> 实现文件（Auth/Network/Protobuf/Mapper）待限流解除后逐文件迁入
> `TiebaCoreService` 实现，清单见下「待迁入」。未编造接口参数。

## 分组处置

| 标签 | 文件数 | 处置 |
|---|---:|---|
| 核心链路 | 50 | 边界与收编本批次落地；内部实现待迁入（见下） |
| 发布相关 | 14 | **砍掉不迁移**（含 ContentSubmission.pb.swift 随砍） |
| Protobuf 生成 | 29 | 原样保留待迁入（生成代码不手改，标注来源） |
| 延后项 | 49 | 台账延后：推荐流/社交/消息/个人主页/收藏历史/签到/视频语音/设置/Fixture |
| 共享支撑 | 13 | 随核心迁入时按需带入 |

## 本批次新增/改写

| 源 | 新路径 | 处置 | 核对结论 |
|---|---|---|---|
| TiebaEntry DTO（Aggregate/ForumSummary/AccountSummary）+ Domain Models | `Modules/Tieba/TiebaModels.swift` | 改写 | 收敛模块边界类型；发布字段砍；cursor 编解码统一；图片 URL 规范化单点 |
| TiebaEntry 数据签名（aggregate/following/search/account/setFollowing）+ TiebaRuntime/AccountStore 语义 | `Modules/Tieba/TiebaCoreService.swift` | 改写 | 协议补齐旧仓缺失的详情/评论数据签名；账号宿主 actor 化；无发布/签到/消息接口 |
| App/TiebaUnifiedPages.swift + UnifiedAdapters 旧投影 | `App/Pages/TiebaProvider.swift` | 改写 | 实现批次1 PlatformContentProvider；映射唯一落点；搜索补 UnifiedFilter 过滤（旧实现未过滤） |
| Features/ForumList、Forum、Search 原生页 | `App/Pages/TiebaPages.swift` | 收编 | 吧列表/进吧/搜索走 UnifiedFeedView+UnifiedCard，注销原生页绕过点；glassEffect 原生；无发布入口 |
| Features/Thread 原生详情/评论 | 统一 `UnifiedDetailView/UnifiedCommentList`（批次1） | 收编 | 数据经 provider.detail/comments；楼中楼映射 replies；不再宿主 ThreadDetailView |
| Core/UI Avatar/MediaGrid、Features/Media/ImageViewer | 统一 `UnifiedImage`（批次1） | 收编 | 模块自带图片查看器不迁移；下载服务待核对后决定是否并入统一管线 |

## 发布砍掉清单（14+1，不迁移）

Compose 2、TiebaContentSubmissionAPI、TiebaPostingBootstrap、
TiebaSubmissionChallenge、MultipartFormData、ContentSubmissionCoordinator、
OwnThreadMutationState、ContentDraft(+Persistence/+Factory)、
ContentSubmission、ContentSubmissionSettings、及
`Core/Protobuf/Generated/ContentSubmission.pb.swift`。
另：旧运行时强制 `setNewThreads/Replies/LikesEnabled(true)` 恒开三行
与设置三开关不迁移；点赞保留为用户点击写操作（统一三大键语义）。

## 待迁入（限流解除后逐文件，核心优先序）

1. Core/Auth 5：AccountStore/AuthSession/LoginWebView/LogoutCoordinator/
   SessionExpirationMonitor + Features/Login/LoginView + Domain Account
   （登录 WebView 宿主、cookie 存储位置字段级核对后落账号宿主）。
2. Core/Network 6：TiebaAPI/TiebaAPIService（瘦身去 submit/社交/消息/
   签到）/TiebaEndpoint/TiebaHTTPClient/TiebaRequestBuilder/TiebaSearchAPI。
3. Protobuf 28 生成文件（除 ContentSubmission.pb.swift）：原样保留，
   FrsPage/PbPage/PbFloor/Personalized/CommonRequest 等标注生成来源。
4. Domain Mapping 3 + Models 核心 12 + Filtering 1：Mapper 输出改为
   本批次 TiebaModels 边界类型。
5. 共享支撑 13 按引用带入；Resources 4 与 LICENSE/LICENSES 随 framework。

## 延后（49，说明）

推荐流 personalizedThreads 细节、社交关系、消息、个人主页、收藏/历史、
签到/自动签到、视频/语音、原生设置页、FixtureTiebaAPI、动画打磨类 UI。
延后不等于砍掉：后续批次按统一层规范逐项收编或登记占位。

## 验证

- 本地自检：括号/import/引用闭环（见 CHANGES）。
- 未编译验证（无本地 Swift 工具链）；推送后 CI macos-15+Xcode 26.3。
- 真机重点：登录态、吧列表、进吧列表、详情/评论/楼中楼、搜索过滤。
