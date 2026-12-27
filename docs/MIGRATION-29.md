# MIGRATION-29 整批修（batch28 真机反馈 6 项）

只修 bug + 琦琦点名规格（评论酷安规格），不推进新阶段。
未 commit、未 push。

## 逐项根因 / 改动

1. **聚合 Menu 点按被吞**
   诊断日志证失败时无 switch 记录，即 selectTab 根本
   没被调用，问题在 Menu 事件层不在状态/渲染。Menu 内
   Button action 在 safeAreaBar + GlassEffectContainer
   里概率被吞。改原生 Picker(.inline) 绑定，set 必经
   selectTab，外观仍系统 Menu 带勾选；圆钮外层描边
   overlay 关命中防遮挡。`HomePage.swift`、
   `ShellTopBar.swift`
2. **微博投票卡没显示**
   真机形状 page_info.card_info.vote_object.vote_list，
   选项键漏 vote_list 整卡不显。补 vote_list 选项键、
   card_info/vote_object 嵌套钻取、选项票数键
   part_num/part_count/vote_num/selected_count、总票
   part_info/part_num、标题 content。`Status.swift`
3. **微博页触底不刷新**
   hottimeline 回假游标 "1"，此前截断为无更多，
   微博推荐触底永不续拉（其余平台正常）。改合成游标
   hot:<页次>:<末帖id>，续拉以末帖 id 作 max_id，
   服务端重掷新批时统一层去重 append；真游标原样用。
   统一层全重复自动续拉上限 3 页防无限。`WeiboAPI.swift`、
   `UnifiedFeed.swift`
4. **顶栏材质统一**
   详情顶栏仍 ultraThinMaterial 全宽底 + safeAreaInset。
   改 safeAreaBar 只放控件、去全宽底、scrollEdgeEffect
   .soft 渐隐、控件各自 glass，同首页新顶栏。关注/
   我的/搜索已走 moduleTopBar 同材质，核对无残留底板。
   `UnifiedDetailScaffold.swift`
5. **悬浮栏太靠上**
   悬浮栏高约 52、下沿距安全区 8，与底栏错位。改高
   56、下沿距安全区 6，同 iOS 26 浮动底栏胶囊一致。
   `UnifiedDetailScaffold.swift`
6. **评论区酷安规格**（Gemini 商议参数，琦琦确认）
   用户名 14 Medium 主题色（楼中楼 13），正文 15.5
   行距 5.5（楼中楼 14/4.5），时间 12，评论间距 12，
   楼中楼灰框内边距横 10 纵 8 圆角 7、条目间距 6，
   评论详情页回复同灰框。`UnifiedComment.swift`

## 改动文件

- `App/Pages/HomePage.swift`、`App/Shell/ShellTopBar.swift`（1）
- `Modules/Weibo/Data/Model/Status.swift`（2）
- `Modules/Weibo/Data/API/WeiboAPI.swift`、
  `App/Unified/UnifiedFeed.swift`（3）
- `App/Unified/UnifiedDetailScaffold.swift`（4/5）
- `App/Unified/UnifiedComment.swift`（6）
- 本台账。工作区 diff 含 batch19–28 未提交改动。

## 验证

- 本地 xcodegen + xtool-beta dev build --ipa 成功
  （exit 0，首编投票票数 ?? 链类型检查超时，拆循环后
  重编过），IPA `xtool/Swifth.ipa` 33,030,650 字节（约 31MB）。
- 真机验证点：切回聚合一次到位（失败开诊断日志看
  switch 记录）、微博投票卡选项/票数、微博页触底续拉、
  详情/关注/我的/搜索顶栏沉浸一致、悬浮栏与底栏
  下沿高度一致、评论区字号行距灰框。
- 风险：微博推荐续拉若服务端恒重掷同一批，去重后
  3 页上限停拉，触底可能只转圈不见新帖（日志可查）；
  投票选项票数字段名仍为防御式多键，票数不显时
  开日志看 poll 形状。
