# 四模块顶栏规范（2026-12-24 新方案，琦琦确认）

取代批次1/1b 三段式与原生大标题方案。研究依据 topbar-sync-research.md。

## 形态（首页/关注/我的/搜索一致）

- 展开两栏：第一行左侧大字（首页/关注/我的/搜索）无其他内容；
  第二行工具栏 = 长条胶囊 + 右侧圆形，四模块等宽（同一宽度公式：
  屏宽 − 边距×2 − 圆直径 44 − 间距 12；合并态再减标题占宽 48 与间距）。
- 上滑：大字 scale 收缩为小字（34→20，左锚点），长条收缩上移与
  第一行合并一栏（左汉字中长条右圆形）；下滑恢复两栏。
- 单一 compact 态：方向累计 12px 翻转 + 弹簧
  spring(response:0.42, dampingFraction:0.86) 落位；顶部 offset≤12
  强制展开；>160px 跳变忽略。占位恒定（contentMargins 顶部恒定
  expandedHeight=108），顶栏 overlay，断反馈环。
- 胶囊/圆形同一 GlassEffectContainer + glassEffectID morph；
  顶栏底衬 ultraThinMaterial 高度随 compact 收缩 + 渐变 mask。
- 与底栏联动：底栏原生 tabBarMinimizeBehavior(.onScrollDown)，
  顶栏同方向语义近似同步。系统 minimize 无 progress 回调，
  不能逐帧锁相；触发距离差异靠真机调 12px 阈值。

## 各模块胶囊/圆形

| 模块 | 胶囊 | 右侧圆形 |
|---|---|---|
| 首页 | 推荐/关注，横向 paging 跟手切换推荐页/关注页（不要搜索框） | 聚合切换 Menu（聚合/微博/贴吧/知乎/X） |
| 关注 | 搜索入口「搜索贴吧和话题」，只搜已关注吧和话题，弹框过滤不跳搜索 tab | 私信 envelope |
| 我的 | 搜索框「搜索设置项」，只搜设置项即时过滤 | 设置 gearshape |
| 搜索 | 热榜/话题横向 paging 跟手切换；顶部工具栏没有搜索栏 | 平台筛选（四平台勾选占位） |

- 底栏搜索模块 Tab(role:.search) 点击效果保持现状不动。
- 首页无发布 + 号，发布功能已砍。
- 信息流/详情统一层不动；UnifiedFeedView 仅新增 onScrollOffset
  透出归一滚动量（0=顶部）供顶栏方向累计，UI 零改动。
- provider 注册恢复批次4 真实实现（批次1b 整文件覆盖曾退回占位）。

## 跟手切换实现

TopBarPagedContainer：横向 ScrollView paging + scrollPosition(id:)，
onScrollGeometryChange 读横向 offset 归一 progress 0...1 驱动
TopBarSegmentedCapsule 玻璃 thumb；点按标签滚页。纵向信息流页内
独立滚动，方向锁由系统手势仲裁。

## 已知风险（真机验）

1. 顶栏/底栏触发距离不一致的短暂形态割裂，调 12px 阈值。
2. 横向 paging 内嵌纵向 ScrollView 的手势与 refreshable 冲突。
3. contentMargins 顶部占位与 NavigationStack/TabView 安全区叠加
   是否双倍占位；paging 容器 ignoresSafeArea(.top) 已处理，
   关注/我的未忽略，真机看顶部留白是否一致。
4. 我的页 List onScrollGeometryChange 归一 offset 基准。
5. Dynamic Type 大字号下标题 scale 与胶囊最小宽。
6. Reduce Motion 未接（弹簧落位应跳变），后续补。

## 2026-12-24 批次8 修订

- 左侧汉字两态放大：展开 40pt（标题行高 44→52，expandedHeight
  随之 +8），合并 scale 到 32pt、44 高行内垂直居中，字高与同排
  44 控件匹配；compactTitleWidth 48→68（两汉字 32pt），合并态
  胶囊相应变窄，四模块仍等宽。
- 4 模块右侧圆形胶囊补齐：首页聚合切换弃 Menu（label+glassEffect
  真机缺失）改普通 Button + confirmationDialog，与关注私信/
  我的设置/搜索平台筛选同构；ModuleTopBar 圆钮加 ultraThinMaterial
  圆底 + clipShape 保底可见。
- 保留小白修复 6721568：泛型 Capsule→CapsuleContent，避免与
  SwiftUI Capsule 形状冲突，未回退。

## 批次9 状态栏沉浸修复

截图问题：状态栏下灰色横带。根因：顶栏底衬 ultraThinMaterial
从安全区顶开始、mask 顶部全实，状态栏区与底衬之间硬边。

修复：底衬向上延伸 safeTop 覆盖状态栏区，mask 顶部透明
渐入（状态栏处 0.55）中段实底部渐出；内容区（统一流/
我的 List/paging）ignoresSafeArea(.top) 可滚到状态栏下；
scrollEdgeEffectStyle(.soft, for: .top) 系统渐变模糊叠加。
overlay 本身不忽略安全区，控件不进状态栏。占位恒定不变。
真机看点：状态栏下无横带、滚动内容模糊连续、顶栏文字
可读、contentMargins 与 ignoresSafeArea 无双倍/负占位。
