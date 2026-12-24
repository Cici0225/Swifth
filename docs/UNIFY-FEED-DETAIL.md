# 信息流 / 详情统一规范与核对表（批次6）

## 规范

各平台信息流页面和信息展开（详情）页面全部统一，同一套组件、
同一布局、同一转场、同一三大键语义，进哪个平台无差别。

| 层 | 唯一实现 | 平台允许 | 平台禁止 |
|---|---|---|---|
| 信息流容器 | `UnifiedFeedView`（App/Unified/UnifiedFeed.swift） | Provider 注入 FeedPage 数据 | 平台自带 Feed/List/ScrollView 信息流 |
| 卡片 | `UnifiedCard`（UnifiedCard.swift） | 字段映射到 UnifiedPost | 平台自带卡片、自绘卡片布局 |
| 详情 | `UnifiedDetailView`（UnifiedDetailScaffold.swift + UnifiedDetailChrome.swift） | bodyBlocks 正文块、评论数据 | 宿主上游详情页、平台 Detail View |
| 评论 | `UnifiedCommentList`（UnifiedComment.swift） | 映射 UnifiedComment；无接口占位 | 平台自带评论 UI |
| 非信息流列表行 | `UnifiedListRow`（UnifiedListRow.swift） | 字段映射 title/subtitle/badge/author | 页面自绘行布局 |
| 数据适配 | `App/Pages/*Provider.swift` | 平台模型 → 统一模型、过滤、降级标注 | 在 Provider 里拼 UI |
| 模块层 | `Modules/*` | 登录 + 内容接口 + 账号宿主 | 任何同类 UI（Feed/Card/Detail/Comment View） |

平台独有字段：先扩 `UnifiedModel.swift`，再由统一层渲染；
平台独有正文形态只进详情 bodyBlocks；无接口如实占位不编造。

## 核对表（batch1-5、batch1b 产出，2026-12-24）

| 平台 | 页面 | 信息流/详情实现 | 结论 |
|---|---|---|---|
| 聚合/关注 | HomePage/FollowingPage（batch1/1b，batch4 版注册表） | UnifiedFeedView → UnifiedCard → UnifiedDetailView（zoom） | ✅ 已统一 |
| 贴吧 | TiebaForumThreadsPage（进吧帖子） | UnifiedFeedView | ✅ 已统一 |
| 贴吧 | TiebaSearchResultsPage | UnifiedFeedView | ✅ 已统一 |
| 贴吧 | 帖子详情/评论 | UnifiedFeedView 内置 navigationDestination → UnifiedDetailView + UnifiedCommentList；未宿主 ThreadDetailView | ✅ 已统一 |
| 贴吧 | TiebaForumListPage（吧列表，非信息流） | 原自绘 HStack 行 → 批次6 改 UnifiedListRow | 🔧 本批收编 |
| 知乎 | ZhihuSurfacePage（推荐/关注/发现/热榜） | UnifiedFeedView | ✅ 已统一 |
| 知乎 | ZhihuSearchResultsPage | UnifiedFeedView | ✅ 已统一 |
| 知乎 | 回答/文章详情/评论 | UnifiedDetailView + UnifiedCommentList；未宿主 ContentViews/CommentsView | ✅ 已统一 |
| 微博 | WeiboFeedPage（推荐/关注） | UnifiedFeedView | ✅ 已统一 |
| 微博 | WeiboSearchResultsPage | UnifiedFeedView | ✅ 已统一 |
| 微博 | 微博详情/评论 | UnifiedDetailView + UnifiedCommentList；未宿主 Tidemeld UI | ✅ 已统一 |
| 微博 | WeiboNoticesPage（消息，非信息流） | 原自绘 HStack 行 → 批次6 改 UnifiedListRow（含 actor 头像映射） | 🔧 本批收编 |
| X | XFeedPage（为你/关注，独立入口不进聚合） | UnifiedFeedView | ✅ 已统一 |
| X | XSearchResultsPage | UnifiedFeedView | ✅ 已统一 |
| X | X 详情/评论 | UnifiedDetailView + UnifiedCommentList | ✅ 已统一 |
| 模块层 | Modules/Tieba、Zhihu、Weibo | 仅 Models/CoreService/AccountHost，无 View | ✅ 无平台 UI |
| 作者/话题 | UnifiedAuthorPage/UnifiedTopicPage（batch1） | 统一层 | ✅ 已统一 |

## 本批改动

- `AGENTS.md`：新增「信息流 / 详情统一硬规则」一节。
- `App/Unified/UnifiedListRow.swift`：新增统一行组件。
- `App/Pages/TiebaPages.swift`：吧列表行改 UnifiedListRow（整文件覆盖 batch2 版）。
- `App/Pages/WeiboPages.swift`：消息行改 UnifiedListRow（整文件覆盖 batch4 版）。
- 其余平台页已统一，无需改动；Provider/模块只留数据适配，现状符合。

## 自检

- 引用闭环：UnifiedListRow 只引用 UnifiedAuthor/UnifiedAvatarView
  （batch1 已有）；TiebaPages/WeiboPages 字段与模块模型核对一致
  （TiebaForumSummary、WeiboNoticeSummary.actorAvatarURL）。
- grep 平台页：无自带信息流 List/ScrollView（吧列表/消息的
  List 仅作容器，行已统一）、无平台 Detail/Card View。
- **未编译验证**（无本地 Swift 工具链），仅括号/import/引用自检；
  推送后 CI macos-15 + Xcode 26.3 验证。
