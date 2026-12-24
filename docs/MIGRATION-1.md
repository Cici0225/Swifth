# MIGRATION-1 台账（批次1：统一层 + 首页壳）

对照 `Cici0225/Swift` main（ae56eb4）App/ 逐行核对后重写，
Swift 6 并发安全、原生液态玻璃。骨架首跑已成功，批次1未编译验证。

| 源路径 | 新路径 | 处置 | 核对结论 |
|---|---|---|---|
| App/UnifiedModel.swift (25.8K) | App/Unified/UnifiedModel.swift | 改写 | 保留平台/富文本/作者/媒体/计数/帖子/评论语义与 Sendable；砍发布字段；旧缓存容错解码在批次2接缓存时按需加回 |
| App/UnifiedAdapters.swift (50K) | App/Unified/UnifiedAdapters.swift | 改写 | 旧版直依赖四平台模块类型；改为 PlatformContentProvider 协议注入，批次2贴吧/3知乎/4微博X 实现注册；聚合只含微博贴吧知乎 |
| App/UnifiedCard.swift | App/Unified/UnifiedCard.swift | 改写 | 只认统一模型；glassEffect 卡片；三大键语义一致 |
| App/UnifiedFeed.swift (44K) | App/Unified/UnifiedFeed.swift | 改写 | 统一列表容器+刷新+降级标注+zoom 转场；分页游标/保活/启动缓存在批次2接真实数据时补 |
| App/UnifiedDetailScaffold.swift | App/Unified/UnifiedDetailScaffold.swift | 改写 | 详情骨架+bodyBlocks 图文块；平台差异只进正文 |
| App/UnifiedDetailChrome.swift | App/Unified/UnifiedDetailChrome.swift | 改写 | 原生 toolbar 玻璃操作组，删自绘模拟 |
| App/UnifiedComment.swift | App/Unified/UnifiedComment.swift | 改写 | 评论/楼层一套；无接口占位 |
| App/UnifiedFilter.swift | App/Unified/UnifiedFilter.swift | 改写 | 过滤/屏蔽规则+存储键四平台共用 |
| App/UnifiedImage.swift | App/Unified/UnifiedImage.swift | 改写 | AsyncImage 统一管线+敏感遮罩+全屏浏览；不引第三方库 |
| App/UnifiedComponents.swift | App/Unified/UnifiedComponents.swift | 改写 | 富文本/作者头/三大键玻璃组/空状态 |
| App/UnifiedAuthor.swift | App/Unified/UnifiedAuthor.swift | 改写骨架 | 作者页骨架，数据 provider 注入 |
| App/UnifiedTopic.swift | App/Unified/UnifiedTopic.swift | 改写骨架 | 话题/来源页骨架 |
| App/ShellTopBar.swift | App/Shell/ShellTopBar.swift | 改写 | 2026-12-24 三段式：左「首页」中搜索框右聚合切换；无发布+号；首页不应用 PiliPlus 搜索栏动效 |
| App/PlatformTab.swift | App/Shell/PlatformTab.swift | 改写 | 聚合/四平台入口，无发布入口 |
| App/ShellRootView.swift (33.7K) | App/Shell/ShellRootView.swift | 改写 | 原生 TabView minimize+search role，删手搓模拟 |
| App/ShellPages.swift (66.9K) | App/Pages/HomePage.swift | 部分改写 | 首页/关注/我的/搜索骨架；设置/我的库/关于随后续批次 |
| App/UnifiedFollowingSearch/Users.swift | — | 延后 | 关注/搜索统合页随批次2-4 数据接入 |
| 四平台 UnifiedPages.swift | — | 延后 | 批次2-4 各平台页 |
| App/TabBarMinimizeProbe.swift | 删除 | 死代码 | 探针文件，原生 minimize 已定版 |
| 骨架 App/Unified/UnifiedPlaceholder.swift | 删除 | 占位 | 统一层落地后删除 |
| 骨架 App/Pages/PlaceholderPage.swift | 删除 | 占位 | HomePage 等替代 |

发布功能全部砍掉：模型/协议/顶栏/入口均无发帖，评论回复保留接口位。
