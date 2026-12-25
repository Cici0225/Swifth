# MIGRATION-18 台账：run41 反馈 20 项 + 第21项 + 微博错误2

基线 main `3f6dc0a`（run47 代码）。依据 `核实报告-run47.md` 逐项改法，
只修 bug、不加下阶段内容。本地 xtool 2.0.0-beta.5 + Swift 6.4.2 编译通过，
IPA 30MB（`xtool/Swifth.ipa`）。真机验证点逐项列明，未验项不声称已修好。

硬规则执行：控件优先系统方案（Menu / Picker segmented / paging
ScrollView / safeAreaBar / scrollEdgeEffect / tabBarMinimizeBehavior /
interactive pop 均为系统）；无原生等价才自拼并注明（长按坐标浮层、
顶栏连续插值、segmented 小数 progress thumb——原生 Picker 不支持
分数进度，沿用既有胶囊由 paging 同源驱动）；信息流/详情统一层，
平台只注入数据；顶栏四模块一致。

| 项 | 改了什么 | 文件 | 真机验证点 |
|---|---|---|---|
| 1 底栏下滑展开 | A/B 前两步：删底部恒定 contentMargins 88；删 simultaneous DragGesture（改原生 paging）。展开仍靠系统 tabBarMinimizeBehavior，不自绘 | ShellTopBar.swift、HomePage.swift | 下滚一屏底栏回收→反向上滚约200pt→滚回顶部，底栏应展开；仍不展开再做第三步（流提升为 NavigationStack 直接子视图） |
| 2 聚合系统 Menu | confirmationDialog 换系统 Menu（勾选、menuOrder fixed），圆钮 Menu 自带 glass 圆样式不外加玻璃 | HomePage.swift、ShellTopBar.swift | 点右上圆钮，菜单在按钮下方展开，非底部大 sheet；圆钮可见 |
| 3 scrollEdgeEffect | 删 ultraThinMaterial 自绘底衬；顶栏 overlay+contentMargins 换 iOS 26 safeAreaBar，边缘效应延伸到 bar 高度 | ShellTopBar.swift | 内容滚到顶栏下有系统渐变模糊，无自绘灰块 |
| 4 汉字连续插值 | Bool 二态改连续 progress（滚动量/72），一棵 Text 字号40→32/位置/占宽与长胶囊左缘同源插值，停稳250ms吸附0/1 | ShellTopBar.swift | 慢滚顶栏汉字连续变小上移、长胶囊同步变窄，无跳变 |
| 5 多图固定方格 | 恒3列基准等宽方格，1-2图同格左对齐，4图2x2，5-6两行，7-9三行，9+第9格+n，间隙4，仅外角圆角，点按整组浏览定位本张 | UnifiedImage.swift | 1/2/4/9/12图帖子逐个看格子与+n，点第3张进全屏停第3张 |
| 6 到顶自动刷新 | 状态机：下滚>200武装、回顶≤8触发，30秒冷却，延迟400ms离顶取消 | UnifiedFeed.swift | 下滚一屏再回顶自动刷新；30秒内重复回顶不刷 |
| 7 长按保存跟手 | 去 contextMenu，长按组合手势拿坐标，148x44保存钮出在手指处并边缘钳制（避上下60pt），震动反馈 | UnifiedImage.swift | 全屏四角长按按钮不越界、中心对手指，点保存成功 |
| 8 全屏单击退出 | 每页单击 dismiss，黑底；浮层开时先收浮层；视频页不加 | UnifiedImage.swift | 单击图片/留白退出，横滑翻页不误退 |
| 9 三键等宽+评论跳头 | 三键 maxWidth 等宽居中；UnifiedPostRoute 锚点，评论键进详情定位评论头 | UnifiedComponents.swift、UnifiedModel.swift、UnifiedFeed.swift、UnifiedDetailScaffold.swift | 三键均分整行；点评论键进详情停在评论头 |
| 10 热评 | 已生效不改逻辑；预取降压见错误2 | UnifiedFeed.swift | 贴吧/微博卡片热评仍在 |
| 11 点文字误开全屏 | 图片占位定框+overlay、contentShape 锁热区，头像同修，详情 pager 加 contentShape | UnifiedImage.swift、UnifiedDetailScaffold.swift | 竖图/长图点图片上下文字进详情不进全屏，格间隙不误开 |
| 12 话题/吧卡 | 贴吧 feed 映射透传头像/成员/帖子数（ThreadMapper 从 forumInfo 填），搜索透传头像（计数服务端无字段保持 nil），详情回填加 os_log 打点；知乎 feed 计数改取 question 下、feedInclude 补两计数 | Modules/Tieba/*、Modules/Zhihu/* | 贴吧卡显头像+关注/帖子数；知乎卡显回答/关注数。知乎 include 未经真机，若 feed 整体报错先回退 include |
| 13 边缘左滑返回 | UIViewControllerRepresentable 恢复原生 interactivePopGestureRecognizer，栈>1允许 | UnifiedDetailScaffold.swift | 正文/置顶图/评论区左边缘滑出；多图翻图不冲突 |
| 14 去三大键+评论头 | 删详情 ActionBar；评论头共X回复+原生 segmented 默认/最新/热门，协议加 sort，微博/知乎映射 hot/非hot（默认与最新接口不能区分如实合并），贴吧/X 沿用默认重拉；切换清游标+generation 防覆盖 | UnifiedDetailScaffold.swift、UnifiedAdapters.swift、Weibo/ZhihuProvider.swift | 详情无三大键；切热门/最新评论重排 |
| 15 详情悬浮栏+藏底栏 | 底部玻璃悬浮栏：写评论入口+点赞/评论定位/收藏/保存原图；藏主底栏；删空壳 UnifiedDetailChrome.swift（无调用方）；写评论补 Provider.postComment 接口，无平台接口如实提示不支持（四平台均无发评论接口，未编造） | UnifiedDetailScaffold.swift、UnifiedAdapters.swift | 详情底栏是悬浮栏非主底栏；点赞收藏生效；保存首图到相册；写评论发送提示不支持 |
| 16 提前预加载分页 | 信息流游标进模型，倒数第5卡哨兵 loadMore，聚合各平台各自游标编码，失败才显重试；评论倒数第5条哨兵、LazyVStack、正常只显 ProgressView | UnifiedFeed.swift、UnifiedAdapters.swift、HomePage.swift、UnifiedComment.swift、UnifiedDetailScaffold.swift | 信息流滚近底自动续页不重不漏；评论滚近底自动续页 |
| 17 楼中楼+作者回复了 | canExpand=shown>2 或 total>shown，预览全量也能展开；作者回复判定含展开数据，文案统一「作者回复了」；展开错误加重试；展开文案「展开全部X条」 | UnifiedComment.swift | 子回复5条预览全量时能展开看全；作者回复在展开区也显标记 |
| 18 快速滚动残影 | A/B 第一步：卡片玻璃改实色+细描边，平台标签去玻璃，ForEach 身份含 routeOwner | UnifiedCard.swift、UnifiedComponents.swift、UnifiedModel.swift、UnifiedFeed.swift | 快速 fling 后反向无重叠残影；仍有再查边缘效应/遮罩 |
| 19 横滑跟手分页 | 原生横向 paging ScrollView，offset 同源驱动 segmented progress，点按动画滚动 | HomePage.swift | 首页/搜索横滑跟手、thumb 同步、松手吸附；同时验底栏收缩不受横向容器影响 |
| 20 平台过滤失效 | 模型去 @State 改 let，.task(id:模型)；模型按 tab 缓存懒建、按钮内原子切换；单平台/聚合返回前按平台过滤 | UnifiedFeed.swift、UnifiedAuthor.swift、UnifiedTopic.swift、HomePage.swift、UnifiedAdapters.swift | 聚合→微博→贴吧→知乎→X→聚合逐个切，卡片平台标记与页一致；快速连切+下拉不回退 |
| 21 横滑误判点击 | 原生 paging ScrollView 系统滚动手势取消卡片点按，横滑与点击互斥（删旧 simultaneous DragGesture） | HomePage.swift | 首页横滑只切推荐/关注不进帖子；点按仍进帖子 |
| 微博错误2 | WeiboError/TiebaError 补 LocalizedError（贴吧原藏在 mapping 文件，移回枚举同处）；微博 captcha/rateLimited 独立 case 不再压 network；游客空 owner 无登录明确抛 notLoggedIn；热评预取批24→8、并发3→2、验证码/限流熔断5分钟 | Modules/Weibo/*、Modules/Tieba/*、UnifiedFeed.swift | 未登录点微博详情提示请先登录（不再 error 2）；登录后详情/评论正常。游客看详情需另接 m.weibo.cn 端点，未做 |

## 风险/未决

- 知乎 feedInclude 新字段未经真机验证，服务端敏感则 feed 整体报错，
  回退点：`Modules/Zhihu/Core/ZhihuAPI.swift` feedInclude 两计数。
- 微博游客详情：选「明确抛 notLoggedIn」而非接游客端点（报告二选一）。
- 第1项只做 A/B 前两步，真机仍不展开需第三步或判定系统限制。
- 第18项只做实色卡 A/B 第一步。
- 写评论四平台无接口，UI 入口+接口位已备，发送如实提示不支持。
- 贴吧搜索吧卡成员/帖子数服务端无字段，保持 nil 不编造。
