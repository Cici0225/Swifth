# MIGRATION-63

batch63：五模块顶栏新布局两行三个控件都用原生
+ 酷安式强模糊色带不透字。本地编译，未 commit/push。
IPA 46,294,457 字节（约 44.1MB）。

## 背景

batch62 原生版真机视频对比酷安：62 版顶栏仍透字
（推荐/关注胶囊底下正文清晰可见，模糊几乎没起
作用），酷安顶栏底是强模糊色带，内容滚上去只剩
色块看不清字。琦琦定方向继续改：顶栏新布局两行
三个控件都用原生，第一行页面信息大小参考苹果
相册，第二行长条胶囊 + 右侧圆形按钮加在一起占据
整行，五模块都这么改。

## batch62 模糊失效根因（查清）

1. **纵向主滚动容器只登记了 `.bottom`、没登记
   `.top`**（ContentScrollViewRegistrar，batch19
   为底栏收缩而设）。首页是横向 paging ScrollView
   包两页纵向 feed，系统启发式把横向容器认作顶栏
   滚动源：纵滚不驱动导航栏大标题收缩，也不驱动
   顶边 scrollEdgeEffect 模糊。搜索页同理（纵向
   容器在横向 paging 内靠登记器）。
2. **内层滚动容器显式 `.soft` 覆盖外层**：
   UnifiedFeedView / FollowingContentView /
   SearchContentView / 我的 List / RSS List 顶边都
   写死 `.soft`，batch62 在 moduleTopBar 外层挂的
   `.soft` 本就同值，但即使外层改强，内层显式值
   仍胜出——强模糊必须逐实际滚动容器改。
3. **胶囊行无材质底衬**：safeAreaBar 里只有玻璃
   胶囊本身，玻璃是透的；边缘模糊没生效时胶囊下
   正文直透。酷安搜索胶囊压在强模糊带上才不透。

## 改动

### 1. 两行三个控件都用原生（ShellTopBar.swift）

`nativeModuleTopBar` 重写，五模块（首页/话题/RSS/
我的/搜索）一致，功能不变：

- 第一行页面信息：系统导航栏大标题
  （`navigationTitle` + `.navigationBarTitleDisplayMode(.large)`，
  大小同苹果相册大标题，滚动系统自动变小标题居中）。
- 第二行长条胶囊 + 右侧圆形按钮占据整行：
  `safeAreaBar(edge: .top)` 一行 HStack，边距 16、
  间距 12，胶囊 flex 占满剩余宽（高 44 玻璃
  Capsule），圆钮固定 48 玻璃 Circle，同
  GlassEffectContainer。圆钮不再放工具栏
  topBarTrailing（batch62 位置），回到胶囊同行
  右侧，聚合 Menu / 编辑 / 齿轮 / 展开搜索 /
  RSS 全部未读 Toggle 功能与图标不变。
- 胶囊内容不变：首页系统分段控件（Picker
  segmented 推荐/关注，横滑经 modeSelection 同步），
  话题搜索入口、我的搜索设置项、RSS 搜索近七天、
  搜索入口胶囊不变；搜索 presentation 模糊作用
  第二行（blurred 参数不变）。

### 2. 强模糊色带不透字（三件套）

- 顶边 `scrollEdgeEffectStyle(.hard, for: .top)`
  （近不透明模糊带 + 分隔线，酷安式强模糊）。
  batch60 `.hard` 糟糕是自定义顶栏色带恒定全高
  不收窄；现带高由系统导航栏 + safeAreaBar
  管理，随大标题收缩同步收窄。逐实际滚动容器
  挂：首页 UnifiedFeedView 新增 `hardTopScrollEdge`
  参数（仅首页传 true，话题/作者/详情等复用处
  保持 `.soft`）、FollowingContentView、
  SearchContentView、我的 List、RSS List；
  moduleTopBar 外层同挂 `.hard` 兜底。旧版回退
  （开关 false）时各容器自动回 `.soft`。
- `ContentScrollViewRegistrar` 同登记
  `setContentScrollView(_:for: .top)`（沿父链逐级，
  同 `.bottom`）：纵向 feed 明确为顶栏滚动源，
  大标题收缩与顶边模糊跟纵滚走。搜索页纵向容器
  经同一登记器受益；话题/我的/RSS 单一纵向容器
  系统可自认，登记不冲突。
- **原生材质底兜底（标注）**：第二行 safeAreaBar
  背景全宽 `regularMaterial` 色带 + 底 hairline
  （primary 0.12，1pt）。即使某容器边缘效果未
  生效，胶囊/圆钮下内容也被材质模糊、不透字；
  第一行标题区靠系统导航栏 `.hard` 边缘模糊。
  代价：第二行底是材质色带观感（batch61 同类，
  琦琦评「还可以」），非纯 scrollEdge 渐隐。

### 3. 回退开关保留

`ModuleTopBarStyle.useNativeSystemBar = true` 默认
新版；旧自定义顶栏 `legacyModuleTopBar` 原样保留，
改开关 false 重编译五模块同时回退 batch61 顶栏，
各容器顶边自动回 `.soft`，功能代码不动。

## 与旧版差异（明示）

- 无两行合并插值动画；第二行常驻不合并进标题行。
- 无标题双击刷新（系统大标题无入口）；底栏双击
  刷新仍在。
- 首页分段 thumb 不跟手逐帧，松手吸附落位。
- 搜索 presentation 整页收缩模糊只作用第二行，
  导航栏系统层不参与。
- 顶栏总高 = 系统大标题 + 第二行，与旧版不同，
  内容首屏位置随之变化。

## 验证

- 本地 xtool 编译出 IPA 46,294,457 字节，未
  commit/push。构建前代理 200；本批无新代码文件
  未跑 xcodegen；警告 1 条为既有（hasCustomSplash
  Sendable 闭包）。
- 未验证（待真机）：五模块强模糊是否真正生效
  不透字（重点首页横向 paging 下大标题收缩与
  `.hard` 带、话题/搜索/我的/RSS 各容器）、
  第二行材质带与标题区模糊衔接观感、圆钮回
  第二行后聚合 Menu 展开与 RSS 长按一键已读、
  大标题大小与相册观感、深浅色下色带。
