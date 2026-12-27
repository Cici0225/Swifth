# MIGRATION-62

batch62：三大键均分热区 + 五模块顶栏系统原生版分支试
+ 取消点赞失败提示必可见。本地编译，未 commit/push。

## 1. 三大键间距与均分热区

- `App/Unified/UnifiedComponents.swift` UnifiedActionBar：
  每键（评论 NavigationLink / 点赞 / 收藏 Button）加
  `frame(maxWidth: .infinity)`，HStack spacing 0 三等分
  整行，各占三分之一热区；点区域任意处触发，不用
  精准点图标。图标+数字在各自区域居中（actionLabel
  同宽、热区高恒 44，batch61 口径不变）。
- `App/Unified/UnifiedCard.swift`：三大键上方加
  padding top 8（与图片/正文距离 = VStack 间距 10
  + 8 = 18，留大）；卡片下边距 14 → 4（三大键贴近
  卡片底部），上边距保持 14。

## 2. 五模块顶栏系统原生版（分支试）

开关：`App/Shell/ShellTopBar.swift`
`ModuleTopBarStyle.useNativeSystemBar = true`（默认新版）。
旧自定义顶栏代码原样保留为 `legacyModuleTopBar`
（ModuleTopBar / ModuleTopBarHost / 跟手胶囊全保留）。
**回退方法**：改开关为 false 重新编译，五模块同时
回退 batch61 顶栏，功能代码不动。

原生版布局（尽量对应旧版，五模块一致）：

- 大字标题：系统导航栏大标题
  （`navigationTitle` + `.large`，首页/话题/RSS/
  我的/搜索），滚动系统自动变小标题居中，
  收缩动画系统自带。
- 长条胶囊：标题下 `safeAreaBar(edge: .top)` 一行，
  玻璃胶囊、高 44、左右边距 16，位置对应旧第二行。
  首页为系统分段控件（Picker segmented，推荐/关注，
  横滑经 modeSelection 同步选中段）；话题搜索入口、
  我的搜索设置项、搜索入口、RSS 搜索近七天胶囊
  内容不变。
- 右圆钮：系统工具栏 `topBarTrailing` 玻璃按钮
  （聚合 Menu / 编辑关注 / 齿轮设置 / 展开搜索 /
  RSS 全部未读 Toggle，功能不变；旧 48pt 内容
  缩放 0.82 适配工具栏约 40pt）。
- 底：系统 `.soft` 滚动边缘渐进模糊（顶/底），
  导航栏系统认、模糊强度给足不透字。

与旧版差异（台账明示）：

- 无两行合并插值动画；胶囊行常驻，不随滚动上移
  合并进标题行（系统大标题只收标题本身）。
- 无标题双击刷新（系统大标题无此入口）；底栏
  双击首页/话题刷新仍在。
- 首页分段 thumb 不跟手逐帧（系统分段无 progress
  入口），横滑松手吸附后选中段落位；点按切换不变。
- 搜索 presentation 整页收缩模糊只作用胶囊行，
  导航栏系统层不参与（旧版顶栏同帧模糊）。
- 顶栏总高与旧版不同（系统大标题 + 胶囊行），
  内容首屏位置随之变化。

## 3. 取消点赞失败提示必可见

核查结论：此前失败文案经 alertMessage didSet +
卡片 onChange 双转发到 toast，toast 为
regularMaterial 小字、底栏上方 96pt，深浅底上
易糊进背景/被悬浮栏视觉吞没，用户没见到。

- `App/Unified/UnifiedActions.swift`：点赞/收藏失败
  文案明说「取消点赞失败，请重试」等，并直达
  `UnifiedToastCenter.shared.show(..., duration: 3.2)`，
  不只靠转发链；成功不提示（不变）。
- Toast 呈现：高对比实色胶囊（primary 底 +
  systemBackground 字，深浅自动反转）、
  subheadline semibold、抬到 124pt（浮动底栏与
  详情悬浮栏上方足够高）、zIndex 999、
  失败类停留 3.2 秒（普通提示仍 2.2 秒）。

## 验证

- 本地 xtool 编译出 IPA（字节见交付报告），
  未 commit/push。构建前代理 200；本批无新文件，
  未跑 xcodegen、工程文件不变。
- 未验证（待真机）：原生顶栏五模块观感与大标题
  收缩（尤其首页横向 paging 容器下大标题是否
  正常收缩、胶囊行与大标题层序）、工具栏圆钮
  尺寸与 Menu 展开、搜索 presentation 模糊范围、
  三大键三分之一热区与间距、失败 toast 可见性。
