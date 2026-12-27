# MIGRATION-25 整批修（真机反馈 8 项）

只修 bug 不推进新阶段。未 commit、未 push。
先询问（Gemini + 查资料两相核对）后按整合方案落地。

## 逐项根因 / 改动

1. **底栏消失 + 滚动重叠残影复发（突发优先）**
   根因（batch24 引入嫌疑组合）：热评逐批续拉在卡片上屏后
   逐批撑高（上限 48 条多轮落表）、聚合 partial 逐平台
   合并重排、信息流每格图片注册 matchedTransitionSource
   与 LazyVStack 复用/底栏 minimize 冲突；关注/搜索页
   body 每帧新建 UnifiedFeedModel 身份 churn。
   改：热评原子提交（见 3）；聚合 partial 只在空列表首绘
   上屏、已有内容整批原子替换；去掉信息流每格转场源
   （详情顶图单点 Zoom 保留，全屏图系统默认转场）；
   关注/搜索模型 @State 稳定持有；四 tab 根视图显式
   `.toolbar(.visible, for: .tabBar)` 防详情藏栏状态残留；
   feed 出现即登记主滚动容器（不等滚动回调）。
   顶/底栏收缩仍全原生（safeAreaBar 占位恒定 +
   tabBarMinimizeBehavior），未自绘。
2. **图片跳（进详情尺寸变化）**
   根因：batch24「先对齐卡片裁切比例、380ms 后展开」
   本质两段几何约束，第二段框高跳变。图片缓存只治
   加载耗时、不治布局跳变（Gemini + 资料核对一致）。
   改：详情 pager 比例第一帧锁死首图原图比例（数据
   宽高比，钳制 0.75–1.91，无数据锁 4:3 不回写）；
   缩略图（thumb 档）垫底、原图（full 档）淡入只换
   像素不改框（UnifiedHeroImageView）；标准 Push，
   酷安式第一帧即最终尺寸。
3. **热评延迟出现**
   根因：卡片先上屏、热评异步逐批回填撑高。
   改：刷新/分页先合并热评再一次上屏（原子提交）；
   未命中并发拉取设 250ms 短超时，超时本轮不补框
   （卡高定死），后台结果只进共享缓存与本地快照，
   下次刷新/冷启与卡片同帧出现。候选首屏前 8 条、
   并发 2、平台轮转、熔断按平台隔离不变；快照同存热评。
4. **加载速度（详情秒开、刷不到底）**
   - 本地快照：首页各 tab×模式/关注页首屏 30 帖（热评
     同存）+ 游标 JSON 落 Application Support，冷启同步
     读入秒出首屏；「进入应用立刻刷新」设置开关默认关
     （关=只读快照手动/到顶才刷，开=启动静默刷新）。
   - 预取：倒数第 6 卡预取下一页；下一屏图片 thumb
     预热；卡片曝光停留 800ms/按压预拉详情+首屏评论
     （并发上限 2、120 秒缓存），点进先缓存同帧上屏
     再静默校准。
   - 图片三级缓存双档（新增 UnifiedImageCache.swift，
     图片类唯一落点）：内存 NSCache（解码降采样图，
     150MB）→ 磁盘 Caches（原字节，300MB LRU）→ 网络；
     thumb 上限 1080px / full 上限 2560px 分目录；
     ImageIO 后台降采样解码；同 key 请求合并、引用计数
     归零取消（离屏取消）。卡片/头像/话题/视频封面走
     thumb，详情顶图 thumb 垫底 + full 淡入，全屏
     thumb 垫底 + full。
   - 加载动画延迟 400ms 才显（首屏/分页页脚固定高
     占位不回弹）：好网不见转圈，刷太快/弱网才见。
5. **视频全屏控件交叠 + 不能滑动退出**
   改：去掉自加右上 X（压原生播放器控件），上下滑动
   跟手退出（位移 >120 或预测落点 >220 退出、未过
   弹簧回弹，黑底同步变淡），与横向进度拖动按方向
   占优区分；VoiceOver escape 动作保留关闭。
6. **记笔记白框**：TextEditor/预览去默认白底
   （scrollContentBackground hidden + 透明底），
   无框融进 sheet 玻璃底（备忘录式，琦琦选 1）。
7. **关注/取关状态回滚**
   根因：等请求回来才翻转，且 loadDetail 异步后到用
   旧真值覆盖 isFollowing，表现为闪烁后自动变回。
   改：乐观更新立即落位 + followTouched 标记，详情
   回填（顶栏与 actions.replacePost）不覆盖手动值；
   仅请求失败回滚并提示；按钮定宽 64、不降透明度，
   snappy 动画不闪。
8. **双击首页/关注刷新**
   双击底栏已选 tab（450ms 内连点，壳层 selection
   binding 检测重选）或双击顶栏「首页/关注」标题，
   滚回顶部 + 手动刷新；手动刷新必有动画：下拉系统
   动画 + 顶部玻璃转圈胶囊（双击/到顶触发同显），
   静默刷新不显。

## 改动文件

- `App/Unified/UnifiedFeed.swift`（1/3/4/8：原子提交、
  快照、预取、延迟转圈、详情预取缓存、手动刷新动画）
- `App/Unified/UnifiedImageCache.swift`（新增，4 图片管线
  + 详情 hero 图）
- `App/Unified/UnifiedImage.swift`（1 去每格转场源、
  4 管线接线、5 视频全屏）
- `App/Unified/UnifiedDetailScaffold.swift`（2 锁比例、
  4 预取缓存上屏、7 关注回滚）
- `App/Unified/UnifiedActions.swift`（7 关注态保护）
- `App/Unified/UnifiedLocalStore.swift`（6 笔记透明）
- `App/Unified/UnifiedTopic.swift`（4 头像管线）
- `App/Pages/HomePage.swift`（1 稳定模型/底栏可见、
  4 快照键+设置开关、8 双击）
- `App/Shell/ShellRootView.swift`（8 底栏双击检测）
- `App/Shell/ShellTopBar.swift`（8 标题双击）
- 本台账。注：工作区 diff 含 batch19–24 未提交改动，
  非本批独有。

## 验证

- 本地 xtool 编译出 IPA（结果见汇报）；真机验证点：
  底栏常驻+收缩展开、聚合/单平台快滚无残影、进详情
  图片不跳、刷新热评与卡片同现、冷启快照秒出、
  正常刷不到底/快刷才见转圈、详情秒开、视频全屏
  无交叠+上下滑退出、记笔记无白框、关注不回滚、
  双击首页/关注滚顶刷新带动画、设置开关默认关。
- 风险：热评 250ms 超时下首刷可能无热评（下轮/冷启
  同帧补齐，属定案取舍）；详情预取增加评论接口压力
  （并发上限 2 + 曝光停留门槛）；底栏双击依赖系统
  重选回调，标题双击为并行入口兜底；快照帖数据可能
  旧于服务端（开关/手动刷新校准）。
