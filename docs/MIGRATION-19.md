# MIGRATION-19 台账：batch18 真机反馈 11 项

基线 batch18（本地 `9f4fb00` / 远程 `b93b201`）。只修 bug、
不推进进度、不做新功能。本地 xtool 2.0.0-beta.5 +
Swift 6.4.2 编译通过（exit 0），IPA 30,615,095 字节
（约 30MB，`xtool/Swifth.ipa`）。未提交、未推送。
控件原生优先：材质
`.regularMaterial` + scrollEdgeEffect、系统 Menu、
`setContentScrollView(_:for:)`、interactive pop 均为系统
方案；无原生等价才自拼并注明（图片上下拖退出跟手动画）。

| 项 | 改了什么 | 文件 | 真机验证点 |
|---|---|---|---|
| 1 微博登录是信息流 | 起始 URL 由 weibo.com 首页改直达 passport.weibo.cn/signin/login（entry=mweibo，登录后回 m.weibo.cn），校验仍 completeLogin 服务端判定 | App/Pages/LoginHosts.swift | 点微博登录直接出登录表单；登录后点校验成功、我的页显账号名 |
| 2 顶栏模糊太透 | 系统材质 .regularMaterial 底叠加 scrollEdgeEffect，向上盖状态栏区，底缘发丝线；栏高收缩时材质同步收缩，两行/合并两状态都不透 | App/Shell/ShellTopBar.swift | 两行状态与合并状态顶栏下内容不透字；深色模式同样 |
| 3 底栏不收缩/突然收缩/触顶才展开 | 根因：首页/搜索横向 paging 容器被系统认作 tab 主滚动视图，纵滚不驱动 minimize。原生 setContentScrollView(_:for:.bottom) 把正在滚的纵向 feed 登记为主滚动容器（零高探针在 feed 内容内捕获 UIScrollView+宿主 VC，滚动时沿父链登记），收缩/展开全由系统 tabBarMinimizeBehavior 驱动 | App/Unified/UnifiedFeed.swift | 首页下滚底栏收缩、反向上滚（不触顶）展开；推荐/关注两页、搜索页同样；关注页同样 |
| 4 X 已登录校验失败 | uid 三路认：twid Cookie（u%3D<uid>）→ home HTML 多种 user_id 写法（转义/数字）→ REST account/settings + UserByScreenName；任一命中仍 UserByRestId 服务端比对，不假成功 | Modules/Weibo/Data/API/XWebAPI.swift | X 网页已登录状态点校验成功；未登录仍如实报错 |
| 5 顶栏收缩方向反 | 第二行胶囊行向第一行汉字行上移合并，汉字原地缩小不下移；栏高随 progress 收缩不留空带 | App/Shell/ShellTopBar.swift | 慢滚：胶囊行上移靠拢汉字行合并一行；回顶展开两行 |
| 6 聚合按钮偏大 | 去 Menu 自带 .glass 按钮样式（自带内边距），改 plain + 四模块统一外加玻璃圆，恒 48 | App/Pages/HomePage.swift | 首页聚合圆钮与关注/我的/搜索同位置圆钮同大；菜单仍按钮下方展开 |
| 7 贴吧/知乎无评论头 | 根因：commentsSection loaded 分支漏 commentHeader（失败分支有，故微博有、贴吧知乎无）。loaded 分支补齐，四平台统一共X回复+默认/最新/热门 | App/Unified/UnifiedDetailScaffold.swift | 四平台详情评论区上方都有评论头；切排序重排 |
| 8 微博详情无返回手势 | 单图详情不用 TabView .page（其横向滚动吃左边缘手势，微博多单图故独缺），单图直显多图才 paging；InteractivePopEnabler viewDidAppear 补启用 + 与内容滚动同时识别 | App/Unified/UnifiedDetailScaffold.swift | 四平台详情左边缘滑出返回；多图详情翻图不冲突；正文/评论区同样 |
| 9 图片全屏滑动退出 | 上下拖动跟手位移+缩小、黑底变淡，松手位移>120 或预测落点>220 退出、未过弹簧回弹；横向占优不接管（翻页照常），minimumDistance 12 不误触单击，长按保存照常 | App/Unified/UnifiedImage.swift | 全屏上下拖图片跟手、松手退出；小拖回弹；横滑翻页、单击退出、长按保存都不受影响 |
| 10 刷新 CancellationError 错误1 | 三层：模型刷新串行化（真刷新在模型自有任务，调用方被取消不连带取消网络，连续刷新等同一任务）；取消错误统一识别（CancellationError/URLError.cancelled/Core cancelled）回取消页静默保留已有内容；失败页不清空已有帖子。聚合单源取消不算失败、整批取消回取消页 | App/Unified/UnifiedFeed.swift、UnifiedAdapters.swift、App/Pages/HomePage.swift | 微博/贴吧连续下拉刷新不出错误提示、不清空；切 tab 后回来内容在 |
| 11 贴吧切聚合没反应 | feedList 按 selectedTab 给 identity，切 tab 必重建并重跑加载；点当前 tab 强制刷新当前模式自愈；聚合圆钮去 .glass 样式（同项6） | App/Pages/HomePage.swift | 贴吧→聚合、聚合→各平台逐个切内容跟随；连点当前项触发刷新 |

## 风险/未决

- 项3 setContentScrollView 登记时机（探针捕获/滚动登记）
  未经真机；若系统 minimize 仍认横向容器，下一步把
  首页/搜索改回单纵向容器+手势切模式（牺牲跟手 paging）。
- 项2 材质底 + scrollEdgeEffect 叠加深浅以真机为准，
  太厚可降 .thinMaterial。
- 项5 栏高收缩改变 safe area inset，滚动进度驱动量
  可能变慢（inset 变化抵消部分 offset），真机看合并
  是否跟手，不跟手调 tracker 除数。
- 项4 account/settings REST 若已被 X 关闭，三路中
  twid/home 两路仍在；真机以实际登录态为准。
- 我的页 List 未登记主滚动容器（单容器无横向抢占，
  理论系统可认），真机若我的页底栏不收缩再补。
