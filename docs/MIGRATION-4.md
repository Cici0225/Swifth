# 批次4台账：微博/X 模块迁移

基线 Cici0225/Swift main（接口文件 SHA 对照）。Modules/Weibo/ios/Tidemeld
实测结构：App 7 / Core 6 组（Media/Net/Paging/Session/Settings/Util）/
Data 2 组（API/Model）/ UI 19 组 / Resources Assets；计划盘点
114 Swift（UI 73/Core 22/Data 12/App 7）。加 App/WeiboUnifiedPages.swift
（516行）、XUnifiedPages.swift（367行）、UnifiedAdapters 微博/X 段。
逐行核对了 WeiboContentInterface（852行）、XContentInterface（505行）
DTO 与静态接口签名、统一页装配与写操作入口。

## 分组处置
| 标签 | 范围 | 处置 |
|---|---|---|
| 核心链路 | App 接口 2 + Core/Data | 边界模型+双协议+双 Provider 本批次落地；Core/Data 内部实现待逐文件迁入 |
| 原生页面 | UI 73 + RootView/ShellBridge/TidemeldApp | 收编统一层，不迁移原生页；登录 WebView 宿主待 Core 迁入时以统一账号页接入 |
| 发布相关 | UI/Compose、postComment、xPublish、makeComposeViewController、composeRequest、回复/引用发布 | 全部砍掉不迁移；点赞、X 转发、关注保留 |
| X 特例 | 为你/关注双态、祖先链、敏感媒体 | X 独立入口不进聚合、未勾选零请求；通知/私信/收藏无接口如实占位，不借微博会话 |
| 资源 | protocol/x-web.json、Assets.xcassets、LICENSE、PRIVACY/TERMS、PrivacyInfo | x-web.json/LICENSE/PRIVACY/TERMS 按 Bundle.main 入 App 包根；Assets 同名合并排除 AppIcon；微博 LICENSE 在 App 包根（分置规则） |

## 新增/改写
| 源 | 新路径 | 结论 |
|---|---|---|
| Weibo/X DTO | Modules/Weibo/WeiboModels.swift | Sendable 值类型+Box 递归；广告 isAd 在 Provider 过滤；敏感标记透传 |
| 静态接口签名 | Modules/Weibo/WeiboCoreService.swift | Weibo/X 双协议+双账号 actor 宿主（微博第一/X第四，登录态独立）；关注流/通知未登录如实抛错 |
| WeiboUnifiedAdapter | App/Pages/WeiboProvider.swift | 推荐/关注、搜索补 UnifiedFilter、本地收藏如实占位不编造接口 |
| XUnifiedAdapter | App/Pages/XProvider.swift | 为你/关注、祖先链 conversation()、回复映射评论、转发保留 |
| Weibo/XUnifiedPages | App/Pages/WeiboPages.swift | 统一列表/四类通知/搜索收编；glassEffect 原生；无发布入口 |
| HomePage 注册表 | App/Pages/HomePage.swift | .weibo/.x 占位换真 Provider，四平台齐；聚合仍只混微博/贴吧/知乎 |

## 待迁入（Core/Data 内部，逐文件）
Data/API（微博/X 接口、x-web.json 协议解析）、Data/Model、
Core/Net、Core/Session（双平台登录态独立存储、cookie）、
Core/Media/Paging/Settings（与统一设置合并评估）/Util、
App/AppGraph/ShellBridge（衔接收敛）、UI/Auth 登录宿主、
表情资源（如微博表情包，fetch-assets 拉取平铺包根不入仓）。
字段级核对后实现双协议替换 Unavailable 占位。未编造接口参数。

## 验证
本地括号/import/引用自检；未编译验证（无 Swift 工具链），CI 验证。
真机重点：微博推荐/关注、热搜搜索、四类通知、详情转发链、评论楼中楼、
点赞、本地收藏标注；X 为你/关注、祖先链、敏感媒体点显、未勾选零请求、
聚合混排三平台齐。
