# AGENTS.md — Swifth 项目宪法

对照 `Cici0225/Swift` 重写的新仓。Bundle ID `com.cici0225.swifth`，
iOS 26 起，全 target Swift 6 语言模式，构建真相源 `project.yml`。

## 终局与边界

- 完整统一 App，进哪个信息流无差别；贴吧为基底，其余平台拆到
  只剩登录 + 内容接口 + 账号宿主；聚合混排只含微博/贴吧/知乎，
  X 只保留独立入口与可选搜索位（未勾选零请求）。
- 不新增自动化操作，写操作用户点击触发；三平台登录态独立存储；
  无接口功能如实占位不编造；角标只反映真实未读；
  不写凭据入仓；保留上游版权/许可证，整体 AGPL-3.0。
- main 只合通过 CI 的 PR；小步提交、一次一个可验证变更；
  同一错误最多重试 3 次，每次说明改了什么，仍失败停下来报告。

## 统一层八类唯一落点（禁止绕过）

落点统一在 `App/Unified/`，模块层只提供登录 + 内容接口 + 账号宿主，
**禁止模块自带同类 UI**；贴吧原生页面收编前由 Entry 托管并登记
台账，不新增绕过点。

| 类别 | 唯一实现落点 | 禁止绕过 |
|---|---|---|
| 卡片 | `Unified/UnifiedCard.swift` + `UnifiedModel.swift` + `UnifiedAdapters.swift` | 模块不得自带信息流卡片；新字段先扩统一模型再渲染；三大键语义四平台一致 |
| 列表 | `Unified/UnifiedFeed.swift` | 不得另起 List/ScrollView 信息流；分页/刷新/保活/降级标注统一，数据源接口注入 |
| 详情 | `Unified/UnifiedDetailScaffold.swift` + `UnifiedDetailChrome.swift` | 不得宿主模块详情页；平台差异只进正文渲染器 |
| 评论 | `Unified/UnifiedComment.swift` | 不得自带评论 UI；无接口平台如实占位 |
| 筛选 | `Unified/UnifiedFilter.swift` | 同类设置合并管四平台；平台独有项登记标注，不另设入口 |
| 转场 | `App/Shell/` 导航 + `Unified/UnifiedComponents.swift` | 全部系统转场；禁止自绘转场动画与自绘底栏/顶栏模拟 |
| 图片 | `Unified/UnifiedImage.swift` | 不得直连第三方图片库或各模块自带查看器；缓存上限统一设置 |
| 账号 | `App/Pages/` 我的页 + 各模块 Entry 账号宿主 | 顺序微博/贴吧/知乎/X；登录态独立；账号管理入口只在设置「账号与数据」一份 |

统一作者/话题页、关注/搜索统合页归入上表对应类别管理。
设置一套分区，经 Entry settingsSnapshot/updateSettings 落回原 store，
搬不了的项 footer 如实标注。

## 原生液态玻璃基线（禁止自绘模拟）

能用系统控件就不自绘；自绘只允许内容本身（富文本、表情、图表），
且登记理由。

- 底栏：`TabView` + `Tab(role: .search)` +
  `tabBarMinimizeBehavior(.onScrollDown)`
- 顶栏/工具栏：`NavigationStack` + `.toolbar` + `ToolbarItemGroup`、
  `.searchable`
- 玻璃材质：`.glassEffect()` / `GlassEffectContainer`、
  `.buttonStyle(.glass)` / `.glassProminent`；禁止 BackdropFilter 式自绘模糊
- 列表/滚动：`List` / `ScrollView` + `LazyVStack`、
  `.scrollEdgeEffectStyle`、`.refreshable`
- 卡片：原生材质 + `glassEffect` 圆角矩形、系统分隔线/阴影
- 详情转场：`NavigationStack` push + `.navigationTransition(.zoom)` +
  `matchedTransitionSource`
- 弹层：`.sheet` / `.popover` / `Menu` / `confirmationDialog`
- 搜索：`.searchable` + searchScopes/筛选 Menu
- 图片：统一图片管线 + 全屏 `.fullScreenCover`，不引入第三方图片库
  （除非核对后证明必要）
- 图标：Icon Composer `.icon` 分层图标

## 逐行核对台账规则

- 按模块分批、每批可编译再推进，不一次性盲搬；每批一个里程碑分支，
  CI 绿 + IPA artifact 才合 main，出包汇报附 Actions run 裸链接。
- 每批建 `docs/MIGRATION-<批次>.md` 台账，逐文件登记：
  源路径 → 新路径 / 处置（原样保留/改写/删除）/ 核对结论
  （规范问题、死代码、同类统一点）/ 验证（CI run 链接）。
- 删除文件必须写理由（死代码/被统一层替代/旧树），删前复核引用归零。
- 上游代码改动注明来源与挑选合入的上游提交，不改上游仓库本身；
  Protobuf 生成代码原样保留并标注生成来源，不手改。
- Swift 6 严格并发报错按批次逐文件消解；必要时单文件降级标注并登记
  台账，不全局关检查。
- 资源规则：知乎表情平铺包根、PNG 不入仓靠 fetch-assets 拉取；
  Assets 同名 catalog 靠资产名不冲突合并，各上游 AppIcon 排除；
  LICENSE 分置（微博 App 包根，贴吧/知乎随各自 framework）。
- CI 固定 macos-15 + `sudo xcode-select -s /Applications/Xcode_26.3.app`；
  runner 排队取消与编译失败严格区分汇报，不盲目连环重试。
  workflow 文件连接器无写权限，修改走网页端。

## 信息流 / 详情统一硬规则（2026-12-24 落实）

各平台（贴吧/知乎/微博/X）信息流页面与信息展开（详情）页面
**全部统一**，无平台例外：

- 信息流唯一容器 `UnifiedFeedView`（`App/Unified/UnifiedFeed.swift`），
  卡片唯一 `UnifiedCard`，详情唯一 `UnifiedDetailView`
  （`UnifiedDetailScaffold.swift` + `UnifiedDetailChrome.swift`），
  评论唯一 `UnifiedCommentList`。同一套组件、同一布局、同一转场
  （zoom）、同一三大键语义，进哪个平台无差别。
- 平台层（`Modules/*` 与 `App/Pages/*Provider.swift`）只留：
  登录 + 内容接口 + 账号宿主 + 数据适配/字段映射
  （平台模型 → `UnifiedPost/UnifiedComment/UnifiedAuthor`）。
  **禁止平台自带信息流/详情 UI**：不得新增平台专属
  Feed/Card/Detail/Comment View，不得宿主上游原生页面
  （TiebaPure、Zhihu Views、Tidemeld UI 等），不得在页面文件里
  自绘卡片/详情布局绕过统一层。
- 平台独有字段先扩统一模型（`UnifiedModel.swift`）再由统一层渲染；
  平台独有正文形态只进统一详情的正文渲染（bodyBlocks），
  不另开详情页。无接口能力如实占位（降级标注/空态），不编造
  平台专属页面充数。
- 非信息流列表（吧列表、消息通知等）同样走统一行组件
  `UnifiedListRow`（`App/Unified/UnifiedListRow.swift`），
  页面只做字段映射，不自绘行布局。
- 新增/修改页面时自检：grep 平台页不得出现自带
  List/ScrollView 信息流、自绘卡片、平台 Detail View；
  规范与核对表见 `docs/UNIFY-FEED-DETAIL.md`，变更同步更新该表。
