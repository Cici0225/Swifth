# MIGRATION-24 整批修（真机反馈 11 项）

只修 bug 不推进新阶段；记笔记/离线缓存按琦琦定案补好。
未 commit、未 push。含 batch22 颜色边距 + batch23 多图参数一并编译。

## 逐项根因 / 改动

1. **热评统一（聚合/微博/X 无、贴吧/知乎有）**
   根因：预取单批上限 8 后不再续拉，聚合混排前 8 条占满名额；
   熔断全局一个冷却，微博限流整批停；微博 hot 接口失败无回退
   （详情默认序有评论、卡片无热评）。
   改：`UnifiedFeed.swift` 分批续拉（批8/并发2、上限6轮）、
   候选按平台轮转、熔断按平台隔离、热排失败/空回退默认序选条；
   灰区 3 行省略/无数据隐藏不变（UnifiedCard）。
2. **切回聚合卡顿**
   根因：聚合等三平台全齐才整页上屏，点选与加载耦合。
   改：Gemini 方案——点选只切界面状态（HomePage selectTab，
   顶栏重置延后一帧）；`AggregateFeedSource.feed(onPartial:)`
   每平台返回即增量上屏（AsyncStream 回主线程合并），
   过滤/排序在非隔离函数后台执行；旧 generation 结果丢弃。
3. **X 昵称头像**
   根因：昵称/头像只在 validate 时记进程内缓存，重启后
   accountSummary 只有 uid+handle，我的页显「已登录」。
   改：`XProvider.account()` 缺昵称/头像时主动 validateLogin
   拉真 profile（记回缓存）；我的页账号行昵称后补 28pt 头像。
4. **改名**：知乎收藏→我的收藏、知乎浏览记录→浏览记录、
   知乎屏蔽设置→屏蔽设置（HomePage/ZhihuPages 全文口径，
   功能后续全平台化）。
5. **详情媒体置顶**：topImages 只收图片、视频留正文下。
   改：`topVideos` 同图片置顶（媒体上文字下，四平台统一；
   知乎独立视频独有区不重复），正文区只留文字。
6. **卡片视频全屏**：格内点击只在小格播。
   改：`UnifiedVideoView` fillsFrame（卡片格）点击解析后
   原生 fullScreenCover + VideoPlayer 全屏播放；详情内嵌不变。
7. **全屏图片 Zoom**：上浮/下沉。
   改：matchedTransitionSource + navigationTransition(.zoom)
   （卡片网格 UnifiedImageView、详情顶图两处）。
8. **进详情图片弹跳**：转场帧比例不一致二次结算。
   改：Gemini 方案——详情首帧对齐卡片首格裁切比例
   （batch23 公式、同 scaledToFill、共用 displayURL 缓存），
   转场后 380ms 平滑展开到原图比例（钳制 0.75–1.91）。
9. **记笔记**：悬浮栏写评论→记笔记，本地存不发平台；
   点击展开原生 sheet（中/大档）TextEditor 长文 + Markdown
   预览（AttributedString 原生解析）；我的页加「笔记」，
   列表一行一条：上小浅字原文标题、下正常字体笔记标题/开头，
   左滑删除。存储 `UnifiedLocalStore`（Application Support JSON）。
10. **离线缓存**：旧按钮实为保存首图到相册（点按闪退、存的不对）。
    改：离线保存正文全文（整帖）+评论（未加载先拉首屏，
    失败如实提示未存全）+笔记（有则一起）；我的页离线缓存页
    同统一信息流卡片一条条排列，点开离线快照详情不发请求，
    长按删除。不再走相册。
11. **全屏关闭键**：右上自拼大灰圆 → 原生小圆玻璃
    （.glass 圆形按钮 + xmark 32pt），图片浏览器与
    全屏视频关闭键统一。

## 改动文件

- `App/Unified/UnifiedFeed.swift`（1/2）
- `App/Unified/UnifiedAdapters.swift`（2 聚合增量）
- `App/Pages/HomePage.swift`（2/3/4/9/10 入口）
- `App/Pages/XProvider.swift`（3）
- `App/Pages/ZhihuPages.swift`（4）
- `App/Unified/UnifiedDetailScaffold.swift`（5/7/8/9/10）
- `App/Unified/UnifiedImage.swift`（6/7/11）
- `App/Unified/UnifiedLocalStore.swift`（新增，9/10）
- 本台账。注：工作区 diff 含 batch19–23 未提交改动，非本批独有。

## 验证

- 本地 xtool 编译出 IPA（结果见汇报）；真机验证点：
  四平台+聚合热评、切回聚合秒切增量上屏、X 昵称头像、
  三处改名、微博详情视频置顶、卡片视频全屏、图片 Zoom
  进出、进详情不弹跳、记笔记编辑/预览/列表、离线保存
  与离线页/快照详情、全屏关闭小圆玻璃；batch22 颜色边距、
  batch23 多图参数一并看。
- 风险：热评续拉上限 48 条/页，评论接口压力高于旧批8，
  已保留并发2+分平台熔断；Zoom 转场在 fullScreenCover
  上的真机表现待验；离线快照详情点赞/收藏等写操作仍走
  平台接口（离线时如实报错）。
