# MIGRATION-68

batch68：顶栏拆白底改系统模糊 + 搜索照原话
+ RSS 恢复布局跟手 + 无用代码清理。
本地编译通过，未 commit/push。
IPA 46,224,985 字节（约 44.1MB）。

## 带数字清单

1. 顶栏：拆过渡白底/强模糊带（TopBarBand
   Background 整删），改系统 scrollEdge
   soft 模糊；不追求高光液态（定向高光描边、
   阴影、.clear 玻璃撤，regular 玻璃+
   0.45 半透衬底）。胶囊屏宽 38% 绝对居中
   缩短、下划线短保留、左汉字固定。
2. 搜索照原话：进出压暗（0.45）淡入上移
   动画，原生 UISearchBar+筛选钮，下面
   胶囊描边搜索历史，下面热搜榜微博/贴吧/
   知乎/X 顺序、每平台双栏（左 1-5 右 6-10）
   前 10，展开层不受过滤勾选裁剪（X 也展示）；
   取消双击（batch66 已删）保留，展开自动键盘。
3. RSS 恢复第一版布局：insetGrouped 原样
   （撤 batch67 圆角卡背景/自绘 insets），
   只换顶栏左 RSS/中全部已读/右更多清阅
   菜单；已读页眉改「已读 N 篇」不再显
   最新未读数。全部/已读双页并排跟手横滑，
   下划线与页偏移同源 progress；只有最右侧
   64pt 起滑出三键，其余横滑切页；三键
   72×3=216 缩窄到 56×3=168。
4. 不动底栏；推送待补（连推四条、长按闪退）
   不修。

## 无用代码清理（删/保留及原因）

删：
- 62-64 原生大标题分支残留：ModuleTopBar
  Style 开关、native/legacy 双路分发、
  legacyModuleTopBar、旧两行收缩版
  ModuleTopBar/ModuleTopBarHost、收缩状态机
  TopBarScrollTracker/ModuleTopBarState 及
  各页 topBar 状态与 handleScroll/reset 喂入。
- 白底过渡带 TopBarBandBackground、高光自绘
  edgeHighlight/shellShadow/描边 overlay。
- 无用参数：blurred、capsuleUsesOwnStyle、
  circleUsesOwnStyle（从无调用方传 true）、
  hardTopScrollEdge 与 .hard 三元、各处
  onScrollOffset 回调链（只喂已删状态机）、
  Metrics 旧两行尺寸字段。
- ShellTopBar.swift 约 620 行→329 行；
  残留引用 grep 归零（useNativeSystemBar/
  legacy/State/Band/edgeHighlight）。

保留及原因：
- FloatingModuleTopBar 一行顶栏本体（现行
  定案）、TopBarSegmentedCapsule 跟手下划线
  （首页/RSS/搜索/话题类页共用）、搜索胶囊/
  入口/圆钮图标、ShellTopBarSearchField
  （关注页弹框在用）、双击标题刷新、
  scrollRegistrar 底栏登记（与顶栏无关，
  底栏收缩在用，不动底栏）。

## 验证

本地 xtool 编译通过（代理 200；首编搜索
参数顺序错误已修后重编成功）。未验证待
真机：系统 soft 模糊压字、搜索展开动画与
双栏热搜、RSS 跟手横滑不误触纵滚/点按、
右缘三键缩窄、恢复后 RSS 布局。
