# MIGRATION-22：信息卡片与底色对调

真机反馈（参照图）：信息卡片和最下面的底颜色反了。参照图
最下面的底是浅灰、卡片是白色；此前 Swifth 底是默认白
（systemBackground）、卡片是浅灰（secondarySystemBackground）。
本批只改颜色，不推进进度、不做新功能；按要求只改代码，
未编译出包、未 commit、未 push。

## 色值选择（系统 grouped 语义搭配）

统一口径收进 `UnifiedSurface`（UnifiedComponents.swift），
页面层不另写色值：

| 层 | 系统色 | 浅色 | 深色 |
|---|---|---|---|
| 信息流底 | systemGroupedBackground | #F2F2F7 浅灰 | 纯黑（grouped 底系统定义） |
| 信息卡片 | secondarySystemGroupedBackground | 纯白 | #1C1C1E，比底浅一档 |
| 卡内灰区 | systemGray5 | #E5E5EA | #2C2C2E |

- 选 grouped 搭配而非 systemBackground/secondarySystemBackground
  非 grouped 搭配：后者深色卡片（systemBackground 纯黑）比底
  （secondarySystemBackground #1C1C1E）更暗，深浅关系反转；
  grouped 搭配浅/深两模式都是底暗、卡亮，且与「我的」页
  List 的 grouped 底+白行是同一套，四模块一致。
- 卡内灰区（热评、引用卡、话题卡）不用
  tertiarySystemGroupedBackground：浅色与底同为 #F2F2F7，
  会和新底色混。systemGray5 浅色 #E5E5EA 比白卡深一档、
  比底深一档；深色 #2C2C2E 比卡 #1C1C1E 浅一档，层级
  底 < 卡 < 卡内灰区（深色）/ 底与卡内灰区均深于白卡且
  彼此可分（浅色）。
- 此前卡内灰区是 `.secondary.opacity(0.08)` 叠在浅灰卡上；
  卡变白后该叠色约等于底色，故一并换实色口径。热评赞数
  徽标（secondary 0.15）、作者平台标签（0.12）、话题图标
  底（0.10）、头像/图片占位（0.12–0.15）是小面积芯片/
  占位，叠在新底色上仍可分，未动。
- 详情页保持白底阅读页（未改）：话题卡/引用卡在详情里
  同走 systemGray5，白底上仍是灰区；与信息流白卡上口径
  一致。
- 顶栏搜索胶囊未聚焦填充 secondarySystemBackground 未动：
  它是材质顶栏上的胶囊，不是信息卡片。

## 改动文件

- `App/Unified/UnifiedComponents.swift`：新增 `UnifiedSurface`
  三色口径（feedBackground / cardBackground / insetBackground）。
- `App/Unified/UnifiedFeed.swift`：UnifiedFeedView 加
  `.background(UnifiedSurface.feedBackground)`。聚合、单平台、
  首页/关注/搜索三模块信息流同一容器，一处生效；
  「我的」List 本就是 grouped 底+白行，不改。
- `App/Unified/UnifiedCard.swift`：卡片底
  secondarySystemBackground → cardBackground（白）；
  热评区、引用卡灰区 → insetBackground。细描边保留。
- `App/Unified/UnifiedTopic.swift`：话题卡灰区 →
  insetBackground；话题页（页头+信息流）整页同底，
  页头不留白带。
- `App/Pages/HomePage.swift`：横向 paging 容器同底色
  （页间/过滚不露白）；贴吧关注空态页同底。

## 验证

- 未编译（按要求先改着、不出包）；下次出包真机看：
  聚合/四平台流底浅灰、白卡浮起；热评/引用/话题灰区
  比卡深且不与底同色；深色模式底黑、卡 #1C1C1E、
  灰区 #2C2C2E 层级分明；顶栏/底栏玻璃在浅灰底上
  观感不变；「我的」页与信息流底色一致。

## 追加：卡片边距参数（参照图像素估算）

参照图宽约 1206px（402pt，3 倍图）估算：卡片左右边距
约 20px≈7pt、卡片上下间距约 30px≈10pt、卡内边距左右
约 40px≈13pt。统一层两处生效，聚合/单平台/四模块一致
（UnifiedCard 全仓仅 UnifiedFeedView 一处实例化，已 grep
核对）；只改代码，未编译出包、未 commit、未 push。

| 参数 | 原值 | 新值 | 落点 |
|---|---|---|---|
| 卡片左右边距 | 14 | 7 | UnifiedFeed.swift 列 `.padding(.horizontal)` |
| 卡片上下间距 | 14 | 10 | UnifiedFeed.swift `LazyVStack(spacing)` |
| 卡内边距左右 | 14 | 13 | UnifiedCard.swift `.padding(.horizontal)` |
| 卡内边距上下 | 14 | 14（不变） | UnifiedCard.swift `.padding(.vertical)` |

- 列内降级标注/空态/加载页脚随列 padding 对齐新卡片边缘。
- 下次出包真机看：卡片贴边程度、卡间缝隙、卡内文字
  左右留白与参照图观感是否一致，估算值可再微调。
