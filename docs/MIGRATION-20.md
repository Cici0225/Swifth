# MIGRATION-20：残影根治 + X 登录密码重复（只修 bug，不推进进度）

真机反馈（2026-12-25 batch19 包）：聚合流快速滚动卡片重叠残影
严重到看不了其他修复；X 登录页密码按一字母出多个（M→MMMMM）。

## 1. 快速滚动重叠残影（反馈18 未修好）

batch18 实色卡/去玻璃/身份含 routeOwner 只降采样成本，
没断逐帧重排链。深查根因（聚合与单平台流同病，统一层）：

| 根因 | 证据 | 修复 |
|---|---|---|
| 顶栏 safeAreaBar 高度随滚动 progress 逐帧收缩（batch19 引入） | `ModuleTopBar.frame(height: barHeight)`，barHeight 由滚动偏移驱动 | 占位高度恒定 `expandedHeight`，视觉材质高仍收缩，合并后下半区透明透出内容；发丝线改 offset 跟 barHeight |
| 滚动偏移写 `@State currentOffset` | `onScrollGeometryChange` 每帧写状态，整列卡片每帧重绘 diff | 偏移改存引用盒 `ScrollOffsetBox`，写入不触发失效 |
| 顶栏 progress 在页面层读取 | 滚动每帧失效连带整页/信息流 | 新增 `ModuleTopBarHost`，progress 只在宿主内读，失效限顶栏 |
| 行 NavigationLink 值逐帧新 UUID | `post.freshPushCopy()` 在 body 内调用 | 新增 `stablePushCopy()`（pushID=feedIdentity），信息流整卡键与评论键改用 |
| 热评逐条落表逐条撑高卡片 | 预取结果逐条 `posts[i].hotComment =` | 整批收集一次落表；缓存回填同样整表一次赋值 |
| 卡高变化带隐式动画 | 吸附 `withAnimation` 事务波及布局 | 行加 `.transaction { $0.animation = nil }` |
| 未变卡片仍逐帧重算富文本/网格 | 卡片非 Equatable | `UnifiedCard: Equatable`（比 post）+ 行 `.equatable()`；整卡 `compositingGroup()` 合成一层（不用 drawingGroup 防文字栅格化发糊） |
| 主滚动容器登记逐帧走 VC 父链 | `activate()` 每帧调用 | 同容器已登记直接返回 |

图片网格恒定方格、头像定框、视频定宽高比，异步加载不改
卡高（已核）；ForEach 身份 feedIdentity 稳定（batch18）。

改动文件：`App/Shell/ShellTopBar.swift`、
`App/Unified/UnifiedFeed.swift`、`App/Unified/UnifiedCard.swift`、
`App/Unified/UnifiedComponents.swift`、`App/Unified/UnifiedModel.swift`。

真机验证点：聚合流快速上下滚动无文字重叠/残影；单平台流
同验；顶栏收缩方向/材质深浅不变，合并后内容从顶栏下透出；
底栏收缩/展开不变；热评出现时卡片不跳动重叠；点卡/评论键
进详情、返回再点仍可进。

## 2. X 登录密码输入重复

核查：微博/X 骨架宿主无注入脚本、无手势、无键盘拦截，
`updateUIView` 不重载，单 WKWebView 实例——原生层不产生
重复输入。嫌疑在页面侧：起始 `x.com/home` 先挂载首页 SPA
再跳转登录 flow（输入监听叠加），且 WKWebView 默认 UA 缺
Version/Safari 标识，X 按内嵌浏览器走异常输入路径。
贴吧登录宿主一直带 Safari UA，未报此问题。

修复（`App/Pages/LoginHosts.swift`）：

- X 起始直达 `https://x.com/i/flow/login`，不经 home 跳转。
- 微博/X 宿主统一 Safari UA（与贴吧同口径）。
- 补 `dismantleUIView` 停载解绑，单实例到底。

四平台同查：贴吧已有 Safari UA；知乎登录此前默认 UA，
一并对齐 Safari UA（`Modules/Zhihu/Login/ZhihuWebAuthViews.swift`，
风控页桌面 UA 不动）；微博随骨架宿主同改。

真机验证点：X 登录页账号/密码逐字输入不重复（含连打相同
字母如 ll）；微博/知乎/贴吧登录输入正常；X 登录后校验仍通。

## 编译

本地 xtool 编译验证见本批汇报（IPA 大小以汇报为准）。
未 commit、未 push。
