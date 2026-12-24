# 批次3台账：知乎模块迁移

基线 Cici0225/Swift main e3d3578。Modules/Zhihu/ZhihuPlusPlus 实测：
App 4（MainTabView/ZhihuContentInterface/ZhihuPlusPlusApp/ZhihuShell）、
Core 15、Models 1、Views 14（Account 3/Components 7/Content 3/Feed 1），
共 34 Swift + Assets/Resources(emoji_mapping.json)/PrivacyInfo；
加 App/ZhihuUnifiedPages.swift。逐行核对了 ZhihuShell DTO、
ZhihuContentInterface 签名、AccountStore、Models 字段、统一页装配。

## 分组处置
| 标签 | 文件 | 处置 |
|---|---:|---|
| 核心链路 | Core 15+Models 1+ContentInterface/Shell DTO | 边界模型+协议+Provider 本批次落地；Core 内部实现待迁入（见下） |
| 原生页面 | Views 14+MainTabView/ZhihuPlusPlusApp | 收编统一层，不迁移原生页；登录 WebView 宿主待 Core 迁入时以统一账号页接入 |
| 发布相关 | postComment/createFavoriteFolder 等接口 | 砍掉：发评论/新建收藏夹不迁移，收藏只切换已有夹 |
| 资源 | Assets/表情56PNG+emoji_mapping.json | PNG 不入仓 fetch-assets 拉取平铺包根；Assets 同名合并排除 AppIcon；LICENSE 随 ZhihuModule framework |

## 新增/改写
| 源 | 新路径 | 结论 |
|---|---|---|
| ZhihuShell DTO+Models | Modules/Zhihu/ZhihuModels.swift | Sendable 收敛；id "kind:rawID"；真话题不冒充 |
| ZhihuContentInterface 签名 | Modules/Zhihu/ZhihuCoreService.swift | 四面 feed/搜索/详情/评论楼中楼/vote/收藏/关注；账号 actor 宿主；关注流未登录如实抛错 |
| ZhihuUnifiedPages+适配 | App/Pages/ZhihuProvider.swift | PlatformContentProvider 唯一映射；搜索补 UnifiedFilter；账号顺序微博/贴吧/知乎/X 中第三 |
| FeedViews/ContentViews/CommentsView | App/Pages/ZhihuPages.swift+统一详情/评论 | 原生绕过点注销；glassEffect 原生 |

## 待迁入（Core 内部，逐文件）
ZhihuClient/ZhihuAPI/ZhihuSignature（签名 x-zse-93/96、游客 cookie、
40352 verificationURL 分流）、AccountStore 登录校验、PagedLoader、
ContentFilter、HTML/JSONValue、CommentEmoji（表情映射）、
LastReadReporter/ReadingHistory、Keychain、AppSettings/Theme/Router
（与统一设置合并评估）、WebAuthViews 登录宿主。字段级核对后实现
ZhihuCoreService 替换 Unavailable 占位。未编造接口参数。

## 验证
本地括号/import/引用自检；未编译验证（无 Swift 工具链），CI 验证。
真机重点：游客推荐流、登录关注流、详情图文块、评论楼中楼、赞同、收藏夹切换、表情渲染。
