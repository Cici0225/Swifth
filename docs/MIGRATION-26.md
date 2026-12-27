# MIGRATION-26 整批修（batch25 真机反馈 7 项）

只修 bug 不推进新阶段。未 commit、未 push。

## 逐项根因 / 改动

1. **离线缓存左滑删除**
   原 ScrollView+LazyVStack 无原生左滑删除，只有长按。
   改原生 List（plain）+ swipeActions 左滑删除，隐藏
   链接箭头保卡片外观，行内距/底色与信息流一致，
   长按删除保留。`UnifiedLocalStore.swift`
2. **重大：信息流无法滑动**
   根因 batch25 每卡按压预取的
   `simultaneousGesture(DragGesture(minimumDistance: 0))`
   与 ScrollView 纵滚手势冲突，整列卡片吞滚动。
   改：去掉该手势，详情预取只走曝光停留 800ms。
   `UnifiedFeed.swift`
3. **热评未见（3 条评论加载吗）**
   门槛本就是评论数 >0，3 条也拉；问题在 batch25
   250ms 竞速全有全无：8 条候选必须全完成才上屏，
   一条慢全批作废，首刷几乎必无热评，后台结果只进
   快照、当前会话切回也不贴回。
   改：结果逐条进进度盒，到截止已完成部分随卡片
   原子/部分上屏（空屏首载等 800ms、已有内容在屏
   等 1500ms 整批替换、分页 1200ms），候选 8→12、
   并发 2→3，未完成的继续后台进缓存/快照；切回该
   tab 首帧贴回已缓存热评（出现即带框，不撑高跳）。
4. **切换平台加载慢空白**
   各平台本有各自快照（home-tab-mode），但模型在
   Menu 点选同帧才建+同步解码快照，无快照平台
   （尤其 X，聚合不含 X）空白等网络；双模式两页
   同时首载抢网络/主线程；立刻刷新开关开时也应
   先显快照（原逻辑已如此，慢在建模型/双页同拉）。
   改：启动后 1.5s 空闲预建全部平台模型读快照；
   无内容平台用聚合已加载帖种子秒显、首显后静默
   刷新校准（开关关也刷种子）；非当前模式不首载。
5. **切回聚合点好几下不切**
   同 4：点选帧建模型/解码 + 双页同拉阻塞主线程，
   Menu 点选像被吞。改后点选只切状态、快照/种子
   秒显、数据后台补；聚合无内容时用单平台帖种子。
6. **全屏图右上 X 椭圆变形闪烁**
   `.glass` 按钮自带胶囊内边距，再定宽 32 +
   clipShape(Circle) 把玻璃底压成椭圆。
   改原生 `.buttonBorderShape(.circle)`，尺寸交系统，
   去定宽/裁剪。`UnifiedImage.swift`
7. **进吧点任意位置重复进入、侧滑返回失效**
   根因组合：话题卡链接目的地里每帧新建
   UnifiedFeedModel（源详情页一更新，吧页模型重建、
   信息流清空重拉，像重新进入）；嵌套 feed 重复
   注册 navigationDestination 与根 feed 冲突，导航
   栈错位、侧滑返回落到重复页。
   改：进吧独立页 `UnifiedForumFeedPage` @State 稳定
   持有模型（Tieba 吧页/搜索页同改）；嵌套 feed
   （进吧/话题/作者）不重复注册目的地，根 feed 一份
   全栈共用；吧页显式底栏 visible + 原生
   InteractivePopEnabler 兜底侧滑返回，详情仍藏底栏。

## 改动文件

- `App/Unified/UnifiedFeed.swift`（2/3/4/7）
- `App/Pages/HomePage.swift`（4/5 预建/种子/单模式首载）
- `App/Unified/UnifiedLocalStore.swift`（1）
- `App/Unified/UnifiedImage.swift`（6）
- `App/Unified/UnifiedTopic.swift`（7 进吧页）
- `App/Pages/TiebaPages.swift`（7 稳定模型）
- `App/Unified/UnifiedAuthor.swift`（7 去重复注册）
- 本台账。工作区 diff 含 batch19–25 未提交改动。

## 验证

- 本地 xcodegen + xtool-beta dev build --ipa 成功，
  IPA `xtool/Swifth.ipa` 32,105,511 字节（约 31MB）。
- 真机验证点：信息流可滑、离线左滑删除、热评首刷
  可见（3 条评论帖也有）、切平台/切回聚合一次到位
  不空白、全屏 X 正圆不闪、进吧点帖进详情/侧滑
  返回吧页/再返回、详情藏底栏吧页恢复底栏。
- 风险：热评截止等待使空屏首载最多多等 800ms
  （换热评可见）；并发 3 拉评论接口压力略增，
  熔断按平台隔离保留；种子帖可能旧于服务端，
  首显后静默刷新校准。

## 聚合切换结论（2026-12-25 琦琦定）
Gemini结论：状态双份、异步竞态覆盖、子视图缓存没重建。根治单一数据源、按平台分桶、信息流id绑平台。按此改；若不是，小心别改错出新bug，保留还原点再找原因。
