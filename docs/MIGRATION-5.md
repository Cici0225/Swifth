# MIGRATION-5 台账（批次5：收尾）

基线：批次0骨架（首跑已出包）+ 批次1统一层/首页壳 +
批次2贴吧、批次3知乎、批次4微博/X 的接口层
（边界模型 / Core 协议 / 账号宿主 / Provider / 统一页）。
四平台 Core 内部实现均未迁入，现为 `Unavailable*CoreService`
如实占位。本批次只做收尾文档、测试骨架、关于页与
Core 迁入总序登记，**不迁 Core、不编造接口参数**。

## 本批次产出

| 路径 | 处置 | 说明 |
|---|---|---|
| `README.md` | 更新 | 现状（骨架+统一层+四平台接口，Core 待迁入）、SideStore/AltStore 重签安装、Bundle ID |
| `docs/MIGRATION-5.md` | 新增 | 本台账：Core 总序、测试重建、图标/资源/表情/LICENSE 清单 |
| `Tests/SwifthTests/UnifiedModelTests.swift` | 新增 | 统一模型基础单测 |
| `Tests/SwifthTests/UnifiedFilterTests.swift` | 新增 | 过滤规则单测 |
| `Tests/SwifthTests/ProviderPlaceholderTests.swift` | 新增 | 占位 Provider / 聚合降级行为单测 |
| `App/Pages/AboutPage.swift` | 新增 | 关于页（骨架与批次1-4 均无），原生液态玻璃；上游/许可证逐项列明 |
| `CHANGES.md`（批次目录，不入仓） | 新增 | project.yml 加 test target 改法、About 入口接线、Info.plist 键核对 |

## Core 逐文件迁入总顺序

总原则：按平台串行（贴吧 → 知乎 → 微博/X），平台内
Auth/登录 → 网络 → 协议/签名 → 映射 → 资源收尾；
每步替换对应 `Unavailable*CoreService` 的一部分，
CI 绿 + 真机单项验证后再下一步。生成代码原样保留
不手改；发布相关文件永不迁入（各批次砍单见
MIGRATION-2/3/4）。

### 1. 贴吧（Modules/Tieba，源 TiebaPure）

1. **Auth**：`Core/Auth` 5 文件（AccountStore / AuthSession /
   LoginWebView / LogoutCoordinator / SessionExpirationMonitor）
   + `Features/Login/LoginView` + Domain Account。
   先字段级核对 cookie 存储位置与登录 WebView 宿主，
   落到批次2 `TiebaAccountHost` actor。
2. **Network**：`Core/Network` 6 文件（TiebaAPI /
   TiebaAPIService 瘦身去 submit/社交/消息/签到 /
   TiebaEndpoint / TiebaHTTPClient / TiebaRequestBuilder /
   TiebaSearchAPI）。
3. **Protobuf**：`Core/Protobuf/Generated` 28 个 `.pb.swift`
   原样保留（除已砍的 `ContentSubmission.pb.swift`），
   标注生成来源；SwiftProtobuf 1.38.1 已在 project.yml 链接。
4. **Mapper**：Domain Mapping 3 + Models 核心 12 +
   Filtering 1，Mapper 输出改为批次2 `TiebaModels` 边界类型；
   共享支撑 13 按引用带入。
5. 资源收尾：Resources 4 + LICENSE/LICENSES 随
   TiebaModule framework；project.yml sources/excludes
   对齐旧仓结论（见 CHANGES.md）。
6. 延后 49 项（推荐流细节/社交/消息/主页/收藏历史/签到/
   视频语音/原生设置/Fixture）逐项收编或登记占位，
   不在本序内一次性搬。

### 2. 知乎（Modules/Zhihu，源 ZhihuPlusPlus）

1. **Client/API/Signature**：ZhihuClient / ZhihuAPI /
   ZhihuSignature（x-zse-93/96 签名、游客 cookie、
   40352 verificationURL 分流），字段级核对后实现
   `ZhihuCoreService` 读接口（feed/搜索/详情/评论）。
2. **登录**：AccountStore 登录校验 + WebAuthViews 登录宿主
   以统一账号页接入；Keychain 存储位置核对。
3. 支撑：PagedLoader、ContentFilter（与统一
   `UnifiedFilterRules` 合并评估，不另设规则）、
   HTML/JSONValue、CommentEmoji（表情映射）、
   LastReadReporter/ReadingHistory。
4. 设置类：AppSettings/Theme/Router 与统一设置合并评估，
   搬不了的项 footer 如实标注。
5. 资源收尾：表情 56 PNG + `emoji_mapping.json` 平铺
   App 包根（PNG 不入仓，fetch-assets 拉取）；Assets 合并
   排除 AppIcon；LICENSE 随 ZhihuModule framework；
   PrivacyInfo 按需。
6. 砍单不变：postComment / createFavoriteFolder 不迁移，
   收藏只切换已有夹。

### 3. 微博/X（Modules/Weibo，源 Tidemeld）

1. **API**：`Data/API` 微博/X 接口 + `protocol/x-web.json`
   协议解析；`Data/Model` 映射到批次4 `WeiboModels`。
2. **Net**：`Core/Net`（请求/cookie/错误分流），
   广告 `isAd` 过滤与敏感标记透传保持在 Provider。
3. **Session**：`Core/Session` 双平台登录态独立存储
   （微博第一、X 第四，互不借会话）；`UI/Auth` 登录宿主
   以统一账号页接入；X owner 路由以账号宿主 owner 补齐
   （现 Provider 传空串）。
4. 支撑：`Core/Media` / `Paging` / `Util`；
   `Core/Settings` 与统一设置合并评估；
   `App/AppGraph` / `ShellBridge` 衔接收敛；
   微博/X 本地收藏接统一层。
5. 资源收尾：`protocol/x-web.json`、LICENSE、PRIVACY/TERMS
   入 App 包根按 `Bundle.main` 读取；Assets 合并排除
   AppIcon；表情 PNG 如有 fetch-assets 平铺不入仓；
   PrivacyInfo 按需；Tidemeld 目录落位后
   sources/excludes 对齐旧仓。
6. 砍单不变：Compose / postComment / xPublish /
   回复引用发布不迁移；点赞、X 转发、关注保留。

### 全局收尾（Core 全部迁入后）

- 删除四个 `Unavailable*CoreService` 与
  `PlaceholderProvider`（引用归零复核后删，台账登记）。
- `UnifiedFeed` 分页游标/保活/分键启动缓存、
  统一模型缓存容错解码按真实数据补齐。
- 关注/搜索统合页（UnifiedFollowingSearch/Users）接入。
- 全量 CI + 真机验收清单逐项过（登录态、聚合混排
  三平台、X 未勾选零请求、详情/评论/楼中楼、搜索过滤、
  表情渲染、敏感媒体点显）。
- Live Activity 如需恢复，单独确认后以 ActivityKit
  原生重做，不搬旧 Extensions 代码。

## 测试重建清单

旧来源：Swift 仓 `Tests/`（Bazel 时代 CoreLogicTests +
runner 脚本，不搬脚本）与 Weibo TidemeldTests 23 +
UITests 1（不在旧 project.yml 编译范围）。
重建为 XCTest target `SwifthTests`（改法见 CHANGES.md）。

本批次已建骨架（只测已落地代码）：

- [x] 统一模型：PostID key、RichText 切分/纯文本、
  Media 宽高比/展示 URL、Post 敏感标记/freshPushCopy、
  Account 登录态、模型 Codable 往返。
- [x] 过滤：屏蔽作者（平台:ID）、屏蔽关键词、空关键词
  不误杀、apply 批量、默认搜索平台不含 X。
- [x] Provider 占位：PlaceholderProvider feed 降级标注、
  detail/写操作抛 unsupported、comments/search/account
  如实空；聚合未注册平台降级标注、X 不进聚合。

待 Core 迁入时逐条核对补齐：

- [ ] 旧 CoreLogicTests 逐条对照：仍成立的改写为
  SwifthTests，依赖已砍发布/旧树的登记删除理由。
- [ ] TidemeldTests 23 文件：随微博/X Core 迁入逐个
  核对，UI 测试（UITests 1）单独评估是否保留。
- [ ] 贴吧 Mapper：Protobuf 样本 → TiebaModels 映射、
  cursor 编解码、图片 URL 规范化。
- [ ] 知乎签名：x-zse-93/96 已知向量、游客 cookie、
  40352 分流（不写真实凭据入仓，样本脱敏）。
- [ ] 微博/X：x-web.json 协议解析、广告过滤、
  敏感标记、祖先链组装、X 未勾选零请求。
- [ ] 过滤与设置存储键迁移/默认值、账号顺序
  （微博/贴吧/知乎/X）。

## 图标 / 资源 / 表情 / LICENSE 清单

### 图标

- 目标：Icon Composer `App/AppIcon.icon`（沿用旧仓定稿
  雨燕图，彩色分层描摹 SVG 入仓）。
- 现状：骨架未入仓，project.yml 中 AppIcon 引用为注释
  占位（`ASSETCATALOG_COMPILER_APPICON_NAME` 未恢复），
  当前包为系统默认图标——**占位状态明示，不冒充定稿**。
- 定稿入仓步骤见 CHANGES.md（加 sources resources +
  恢复图标名设置 + CI 自检包内图标）。
- 三上游 Assets.xcassets 各自 AppIcon 一律排除，
  只用壳图标（旧仓结论不变）。

### 资源

| 资源 | 落位 | 入仓 | 状态 |
|---|---|---|---|
| 知乎表情 56 PNG | App 包根平铺 | ❌ fetch-assets 拉取 | 待知乎 Core |
| `emoji_mapping.json` | App 包根平铺 | ✅ | 待知乎 Core |
| 微博/X `protocol/x-web.json` | App 包根（Bundle.main 读） | ✅ | 待微博 Core |
| 微博表情 PNG（如有） | App 包根平铺 | ❌ fetch-assets | 待核对 |
| 三上游 Assets.xcassets | App resources 合并（资产名不冲突） | ✅ | 待各 Core |
| 贴吧 Resources 4 | TiebaModule framework | ✅ | 待贴吧 Core |
| PrivacyInfo（知乎/微博） | 各自模块按需 | ✅ | 待核对 |
| Live Activity 资产 | 不迁移 | ❌ | 如需另行确认重做 |

### LICENSE（分置规则不变）

| 来源 | 许可证 | 落位 | 状态 |
|---|---|---|---|
| 整体 | AGPL-3.0 | 仓根 `LICENSE` | 待入仓核对 |
| TiebaPure（贴吧） | 随上游声明 | TiebaModule framework（LICENSE/LICENSES） | 待贴吧 Core |
| ZhihuPlusPlus（知乎） | 随上游声明 | ZhihuModule framework | 待知乎 Core |
| Tidemeld（微博/X） | 随上游声明 + PRIVACY/TERMS | App 包根 | 待微博 Core |
| SwiftProtobuf 1.38.1 | Apache-2.0 | SPM 依赖，关于页列明 | 已声明 |

关于页（`App/Pages/AboutPage.swift`）逐项列明上游与
许可证；LICENSE 全文随 Core 迁入后，关于页再补全文
入口（包内文件读取），不删除弱化声明。

## 验证

- 本地自检：Swift 括号/import/引用闭环（见 CHANGES.md）。
- **未编译验证**（无本地 Swift 工具链）；推送后 CI
  macos-15 + Xcode 26.3 验证。test target 需按
  CHANGES.md 改 project.yml 后，CI 另跑
  `xcodebuild test` 才算测试通过——出 IPA 绿不等于
  测试绿，汇报时分开说。
- 真机重点：关于页入口与玻璃效果、默认图标占位确认。
