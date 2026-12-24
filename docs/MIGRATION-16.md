# MIGRATION-16 整批合并记录

基线：远端 main `67599ba`（run27 成功）。本批把四路 overlay
合并为单一 overlay（路径镜像仓库，整文件覆盖同路径）：

- batch16-a：壳/我的/圆胶囊/重叠/底栏（反馈 1–4）
- batch16-b：卡片三键/评论/点赞/收藏/热评/视频（反馈 5–8）
- batch16-c：详情重排/话题/更多/评论布局/标准 push
- batch16-d：batch14 落位（tieba-live / resources / zhihu-unique，79 文件）

合并后共 94 文件（含本文）。未编译、未真机，推送后以 CI +
真机为准。发布功能已砍，本批无发布入口/接口。

## 反馈 1 底栏始终不收缩

根因不在 `tabBarMinimizeBehavior(.onScrollDown)` 挂法，而在
滚动容器识别：首页/搜索旧结构是横向 paging ScrollView 包两页
纵向流，系统认定的 tab 主滚动视图是横向容器；关注/我的内容
短且滚动容器 `ignoresSafeArea(.top)` 脱离安全区。

- 双模式页同一时刻只渲染选中模式的流（`TopBarModeContainer`
  替代横向 paging 容器），每 tab 只有一个纵向主滚动容器；
  胶囊点按 + 横滑手势（横向位移占优、simultaneous 不抢纵滚
  与点按）切换，thumb 弹簧动画落位，不再跟手 paging。
- 首页推荐/关注模型缓存（`feedModels`），切回不重拉；聚合
  来源切换才重建模型；切模式顶栏复位展开。
- UnifiedFeed / 我的页 List 去 `ignoresSafeArea(.top)`。
- 代价：切模式流滚动位置回顶（模型内容保留）。内容过短不可
  滚的 tab 系统本就不收缩，长内容接入后自动生效。贴吧单选
  关注页为空态（无关注流接口），同样不收缩，属预期。

## 反馈 2 顶栏圆胶囊可见

ShellTopBar 显式 HStack 占宽、圆钮 48、tint+描边+阴影、去
clipShape/双层 material；胶囊 `minWidth:0 + layoutPriority(0)`、
圆钮 `layoutPriority(1)`，长胶囊先收窄、圆钮恒占位。四页圆钮
均为普通 Button + `TopBarCircleIcon`，一处修四页覆盖。

## 反馈 3 我的页

顺序：账号登录（四平台真状态/登录/登出，贴吧登录宿主已接入
不再拦截）→ 我的关注 → 我的收藏（ZhihuCollectionsPage）→
浏览记录（ZhihuHistoryPage）→ 离线缓存。我的关注/离线缓存
未接入，如实占位不冒充可达。设置移出列表：顶栏搜索长胶囊
右侧齿轮圆胶囊点开设置 sheet（账号与数据/外观/通知/隐私/
屏蔽设置/关于；屏蔽设置接 ZhihuBlocklistPage，关于接
AboutPage 许可证目录），长胶囊文字即时过滤设置项。

## 反馈 4 帖子与控件重叠

`moduleTopBar` contentMargins：顶 = 展开顶栏高 + 8、底 = 88，
沿环境传到页内唯一纵向容器（流/List 四页一致）；顶/底
`scrollEdgeEffectStyle(.soft)`；卡片区顶部 padding 10→2 不再
叠加占位；长胶囊收窄给圆胶囊留位（见反馈 2）。

## 反馈 5 评论不加载 / 点赞收藏不可用

根因是 UI 没接线：详情 comments 恒空、无 provider.comments
调用、ActionBar 回调空闭包、协议 comments 丢弃 nextCursor、
微博/X setCollected 抛占位错。

- 协议新增 `commentsPage`（带 nextCursor，默认转发旧 comments
  单页）；四 Provider 覆盖真分页（知乎 hot、微博 hot、X 回复
  串、贴吧楼层；hasMore=false 时游标置 nil）。贴吧帖子 ID
  无效如实抛错，不再静默回空冒充无评论。
- `UnifiedProviderRegistry` 为统一层按平台取真 Provider 的
  唯一注册表；`UnifiedActionModel` 卡片/详情共用：乐观更新、
  失败回滚+alert、未登录先查真登录态提示去「我的」不发请求、
  防重入、routeOwner/authorID 透传 post 真值。知乎点赞位走
  vote/upvotes。
- 详情进入即并发拉 `provider.detail`（正文/计数/赞藏真值；
  贴吧借此在同一实例登记 firstPostID）+ 评论第一页；详情
  失败保留 feed 帖并明示「详情加载失败，当前为列表内容」+
  重试；评论加载中/失败+重试/空态/加载更多（按钮+触底自动、
  去重、游标不前进停分页）/没有更多，状态齐全。
- 收藏：知乎真收藏夹、贴吧真接口；微博/X 无真接口改本地
  收藏 `UnifiedLocalFavorites`（UserDefaults 键集合、映射读回
  isCollected、免登录；X 键用原帖 id）。只存 id 不存正文，
  收藏列表页不在本批。详情更多面板收藏与三键同走此路。
- 评论赞：微博/知乎 Core 真接口、X 评论=回复帖走 setLiked；
  贴吧 Core 无楼层赞签名，`supportsCommentLike=false` 只显示
  赞数不给假按钮。
- 贴吧卡片点赞/收藏：firstPostID 缓存缺失时先拉详情登记再
  写（自愈），不再报错让用户先开详情。

## 反馈 6 卡片三键

去 GlassEffectContainer/.glass 按钮，改普通图标+数字（.plain、
footnote、active 填充+强调色、进行中禁用半透明）；顺序四
平台统一 评论 / 点赞 / 收藏，右键收藏非转发。知乎点赞位为
赞同 thumbsup、其余 heart，位置一致。计数万/亿缩写一致，
nil 只显图标不编造 0。卡片评论键 NavigationLink 直进详情
（依赖 UnifiedFeedView 的 navigationDestination 注册，已保留）；
详情评论键滚动到评论区。

## 反馈 7 热评区

卡片三键上方灰底圆角区：左上赞数徽标、「用户名：内容」
footnote 三行省略；无热评不渲染不占位。模型
`UnifiedHotComment` + `post.hotComment`（可选字段）。
四平台 feed summary 均无热评字段，feed 侧无数据不编造、暂
不显示；详情评论热评第一条真值回填，详情内后续刷新不清除。
feed 热评待 Core summary 带出后再在 Provider 映射填充，
UI 已就绪。

## 反馈 8 视频

此前除知乎详情独有区外全平台无播放器：微博/X 视频点开进
看图浏览器对 mp4 无限转圈，贴吧视频块标成 image 块同病，
知乎卡片视频点开只看封面。

- `UnifiedMedia.videoRef` / 正文块 `videoRef` 播放键
  （`direct|<mp4/m3u8/mov>` 或
  `zhihu|<videoID>|<contentID>|<contentType>`）；
  `UnifiedVideoRef.direct` 只认明确可播流，封面/网页返回 nil。
- `UnifiedVideoView` 统一播放器：封面+时长角标、点按才解析
  （direct 直链 / 知乎 play_info 经协议 `resolveVideoURL`）、
  敏感遮罩点显、无地址/解析失败如实报错+重试、离屏暂停。
- 媒体网格/看图浏览器/详情正文块 kind=.video 一律分流
  播放器；图片浏览器失败态补 ContentUnavailableView；
  UnifiedImageView 视频不再进看图浏览器。
- 贴吧视频块改标 .video + media.url 封面优先 + videoRef；
  知乎 feed/block media 带 videoRef 卡片可播；详情知乎独立
  视频由独有区承载时媒体区滤除重复视频封面。

## 详情重排 / 话题 / 更多 / 评论布局（batch16-c）

- 转场标准 push：UnifiedFeed 去 zoom（matchedTransitionSource/
  navigationTransition(.zoom)/@Namespace 全删）。
- 图片置顶：正文块图片抽到顶部（图文混排统一图上文下），无
  正文块用 media 非视频图；多图 TabView .page 原点指示器
  横滑、默认第一张，单图不显指示器；点图进整组全屏浏览；
  文字在下；视频块仍在文字区走统一播放器。pager 比例按首图
  钳制 0.75–1.91。长图徽标仅宽高齐全且高≥2.5×宽时显
  「长图」，尺寸缺失不判定。
- 详情顶栏固定（safeAreaInset，隐藏系统导航栏）：左返回圆钮
  紧挨头像，右用户名列（下行时间+杂项），右关注胶囊
  （glassProminent，真调 setFollowingAuthor，失败提示不翻转；
  详情加载后关注态以真值对齐）+ 更多圆钮同一水平线。
- 话题卡（正文下，无主题不渲染不占位，统计缺失隐藏不填 0）：
  微博正文首个 #话题#，阅读/讨论经新增
  `WeiboCoreService.topicSummary`（协议默认 nil，Live 复用
  searchStatuses 的 topicHeads）+ `WeiboProvider.topicStats`
  详情页异步后补，失败只显话题名；X 帖内标签前 3 位横滑卡、
  副标题其余标签、只显不可点无统计；知乎所属问题标题 +
  回答/关注（0 视为未知隐藏），问题标题不再与正文重复；
  贴吧所属吧名点按进吧（UnifiedFeedView+forumFeed），关注/
  帖子统计帖内无字段隐藏。模型 `UnifiedTopicRef` +
  `post.metaText/topics`，详情刷新缺话题/杂项时保留 feed 真值。
- 更多圆钮底部面板（sheet 高 190）：一行五项 复制（全文）/
  收藏/屏蔽/复制链接/更多（ShareLink 系统分享），底取消
  胶囊；无举报、无微信朋友圈。收藏走 UnifiedActionModel；
  屏蔽写 UnifiedFilterStore.blockedAuthorIDs（四平台统一本地
  屏蔽）；链接为四平台规范 URL。
- 全屏图片长按：contextMenu 只一项「保存原图」（下原图 URL
  写相册，权限/失败如实提示；project.yml 已有
  NSPhotoLibraryAddUsageDescription）；单图全屏不显圆点指示器。
  UnifiedImageView 新增 `opensBrowser`（详情 pager 接管点按）。
- 正文/评论长按 `.textSelection(.enabled)` 原生拷贝/全选。
- 评论布局：头像 | 用户名+楼主徽标（+贴吧楼层）/ 回复@x
  （`UnifiedComment.replyToName`，有则显）/ 正文 / 底行左
  「楼主回复了」+时间、右赞（真接线，见反馈 5）+回复数；
  子回复缩进保留。回复数微博 childCount、X repliesCount 为
  真值，知乎/贴吧为已加载子回复数，为 0 隐藏。楼主判定靠
  作者 id 比对，id 缺失不显不猜。

## batch14 落位（batch16-d）

- tieba-live（50 文件）：batch10 贴吧 9 + batch11 贴吧 35
  （`TiebaUserProfileAPI.swift` 不放，main 已有 batch12
  portrait 版）+ batch14 改版覆盖（TiebaLiveCoreService/
  TiebaLiveMapping/TiebaLoginHostView 新增，TiebaCoreService
  只留协议，Unavailable/TiebaAccountHost 删除，TiebaProvider
  默认注入 TiebaLiveCoreService，LoginHosts .tieba 切
  TiebaLoginHostView，Auth/Network 修复版）。贴吧关注 tab
  功能等价隐藏：单选关注页空态、聚合关注流跳过贴吧，
  Provider feed(.following) 仍抛 unsupported 兜底。
- resources（15 文件）：PrivacyInfo 四份（App/Tieba/Zhihu/
  Weibo，required-reason 类别复扫结论不变）；根 LICENSE
  （AGPL-3.0）+ NOTICE.md；Modules/Zhihu/LICENSE 随
  framework；Modules/Weibo/LICENSE+docs/PRIVACY/TERMS 入
  App 包根；知乎表情 emoji_mapping.json（56 条）+
  scripts/fetch-assets.sh（56 PNG 上游固定提交拉取，CI
  workflow 已有 fetch 步不改 workflow）；.gitignore 表情 PNG
  路径改新扁平布局；project.yml 以图标修复版为基，
  `ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon` 保留，
  x-web.json 仍 App 包根 + WeiboModule excludes，资源落位
  防 duplicate（framework 递归源 excludes 后显式 resources
  单列）；AboutPage 升级既有文件接许可证目录（不新增
  AboutView 防重复类型），入口在我的页设置 sheet「关于」。
- zhihu-unique（10 文件）：在线历史、本机历史、zvideo、
  收藏夹、屏蔽名单编辑、连续阅读、问题关注；详情独有区
  ZhihuDetailExtrasView 挂统一详情骨架（正文/话题卡之后）。
  模型增量：UnifiedBodyBlock.Kind .video + videoRef、
  UnifiedViewerState.isFollowingQuestion、UnifiedPost
  questionID/videoRef（与 batch16-b/c 新字段并存，均为带
  默认值纯增量）。

## 已知缺口 / 未验

- 未编译未真机：Swift6 并发（@Observable/@MainActor/async let）、
  卡片内层 NavigationLink 点按优先级、glass/safeAreaInset/
  contentMargins 传导、AVPlayer 对微博/X/贴吧直链的
  Referer/过期签名、HomePage 自定义 init + 模型字典、
  simultaneousGesture 横滑误触，均待 CI + 真机。
- 顶栏设备/IP：仅微博有 region+sourceText，无独立 IP 字段；
  X/知乎/贴吧下行只显时间（X 退显 handle）。不编造。
- 关注态初值：仅微博映射 authorFollowing；X/知乎/贴吧详情
  刷新前可能把已关注显成「关注」，详情真值到达后对齐，
  接口本身多为幂等 set。
- 知乎 feed summary 无 vote/收藏态，卡片赞藏初始态可能与
  真值不符，进详情拉真详情后对齐。
- 本地收藏（微博/X）无列表页、不同步云端；热评 feed 侧暂无
  数据不显示。
- 贴吧话题卡关注/帖子数、知乎话题卡仅回答帖有、微博话题
  统计需登录且每次进详情多一次搜索请求（可加缓存/节流）。
- 贴吧评论 threadPosts 是否含主楼未验证：若含 1 楼，评论区
  会出现楼主主楼一条，真机确认后可在 Provider 过滤 floor==1。
- zvideo content_type 未真机验证；连续阅读为 push 新详情非
  同页滚动；收藏夹内只拉第一页；TA 收藏夹入口未挂作者页。
- project.yml 中 NSPhotoLibraryUsageDescription（文案为选图
  发布）与 NSMicrophoneUsageDescription 无代码用途，建议删，
  本批保留原键未擅自删，推送批次确认后只动 project.yml 两行。
  保存原图用的 NSPhotoLibraryAddUsageDescription 保留。
- UnifiedPost.topics 为非可选带默认值字段：合成 Codable 解码
  旧缓存数据（缺 topics 键）会失败；当前 Codable 主要服务
  导航 Hashable，未见持久化旧数据，若后续落盘需补容错解码。

## 回退

整批回退：以基线 main `67599ba` 同路径原件覆盖本批 94 文件
（新增文件删除：UnifiedActions.swift、UnifiedTopic.swift、
docs/MIGRATION-16.md、tieba-live/zhihu-unique 新增文件、
LICENSE/NOTICE/PrivacyInfo/emoji 等资源文件），协议新要求与
UnifiedModel 新字段须整批一起退，不能只退 UI 或只退 Provider。
单路回退同理按各路文件清单覆盖基线原件，但冲突文件
（HomePage/UnifiedFeed/四 Provider/UnifiedAdapters/
UnifiedComment/UnifiedDetailScaffold/UnifiedImage/UnifiedModel）
已人工合并多路功能，单路回退会连带丢其他路功能，须按合并
记录逐 hunk 摘除，不要整文件覆盖。
