# MIGRATION-27 整批修（batch26 真机反馈 11 项）

只修 bug + 琦琦点名小功能（开屏/投票/账号主页入口），
不推进新阶段。未 commit、未 push。评论定位两个不改。
聚合切换还原点：`docs/restore-batch27/`（HomePage/
UnifiedFeed/UnifiedImage 改前副本 .bak，不参与编译）。

## 逐项根因 / 改动

1. **详情底栏没隐藏与悬浮栏重叠**
   `.toolbar(.hidden, for: .tabBar)` 被根页
   `.toolbar(.visible, for: .tabBar)`（batch25 底栏消失
   修复）覆盖不生效。改 InteractivePopEnabler 内 UIKit
   引用计数隐藏 tabBar（嵌套详情保持隐藏、pop 归零
   恢复），与 toolbar 声明双保险。
   `UnifiedDetailScaffold.swift`
2. **屏蔽按钮正文下方四平台统一、再点取消**
   此前仅知乎独有区有且只能屏蔽。统一详情正文/话题/
   投票后加屏蔽行，本地过滤 toggle（再点取消、行内
   提示），更多面板共用同一状态；知乎同步平台屏蔽/
   取消接口（原独有区按钮删除去重，行为不丢）。
   `UnifiedDetailScaffold.swift`、`ZhihuPages.swift`
3. **开屏动画 + 自定义开屏图**
   默认白底雨燕图标（SplashIcon imageset，由 AppIcon
   512px 派生）缩放淡入约 0.9 秒淡出，期间后台读聚合
   双模式快照预热、首页在开屏下建模，到时必退不等
   网络。设置「开屏图」PhotosPicker 选图（长边压
   1200px JPEG 存 Application Support）/恢复默认。
   `App/Shell/SplashView.swift`、`SwifthApp.swift`、
   `HomePage.swift`（设置区）、Assets SplashIcon
4. **顶栏下边缘渐隐毛玻璃**
   regularMaterial 矩形向下多延 28pt + mask 线性渐变
   最后 28pt 实→透，删 Divider 明显边界线。
   `ShellTopBar.swift`
5. **点状态栏回顶自动刷新取消**
   到顶刷新状态机不分来源。改大幅跳变（>160pt 一帧
   到顶=状态栏点按/程序滚顶）不刷新并解除武装；
   手动上滑逐帧回顶照常、双击刷新走显式令牌不受影响。
   `UnifiedFeed.swift`
6. **切回聚合点好几下（按 Gemini 结论根治）**
   状态双份（selectedTab/modelsByTab 分开 @State）+
   feedList 缺模型时 body 现建新模型 + 同 tab 再点只
   刷新不重建视图，状态/视图脱节后要点好几下。
   改单一数据源 HomeFeedStore：selectedTab 唯一真值、
   模型按平台分桶、select 原子切换（先备模型+种子再
   切）、body 绝不现建模型、feed identity 绑
   平台+模式+自愈令牌（同 tab 再点强制重建+刷新）。
   帖 identity 本就带平台前缀（feedIdentity），异步
   结果按模型分桶 + generation 守卫不覆盖他平台。
   若真机仍复现，按还原点回退再找原因。
   `HomePage.swift`
7. **我的页账号进主页、左滑重登/删除**
   此前点按原地弹确认框。改已登录点按进统一作者主页
   （微博/X 真作者流，贴吧/知乎接口未接入如实占位），
   左滑出现重新登录/删除（删登录态，禁全滑防误触）；
   未登录点按进登录页不变。`HomePage.swift`
8. **所有图片全屏原生 Zoom 真生效**
   上一版没生效两因：batch25 去掉了信息流每格
   matchedTransitionSource（卡片图无源、退化上浮/
   下沉）；浏览器内嵌 NavigationStack 做 Zoom 目标
   morph 不生效，详情源 id 还在 cover 里读可变状态。
   改每格独立命名空间恢复转场源（卡片/网格/引用卡
   全覆盖）、浏览器去内嵌导航栈（关闭钮改悬浮玻璃
   圆）、详情源 id 点按瞬间定死。
   `UnifiedImage.swift`、`UnifiedDetailScaffold.swift`
9. **视频封面溢出卡片**
   封面 aspectRatio .fill 无定框，上报尺寸超网格格高，
   热评/三大键压视频、时长徽标溢出。改占位色定框 +
   overlay 播放层（同图片格口径），内容不参与定尺寸。
   `UnifiedImage.swift`
10. **微博投票显示**
    统一模型加 UnifiedPoll，卡片/详情正文下统一投票卡
    （选项+票数+占比条+参与人数，缺失不编造，只展示
    不投票）。微博 Status 防御式多路解析
    vote_info/poll_info/page_info 投票卡形状，经
    WeiboPollSummary 边界模型注入。
    `UnifiedModel.swift`、`UnifiedCard.swift`、
    `Status.swift`、`WeiboModels.swift`、
    `WeiboLiveCoreService.swift`、`WeiboProvider.swift`
11. **触底不加载、触底动画**
    刷新中触底哨兵被 guard 吞且不重触发；整页去重
    为空游标前进后哨兵不重触发卡死。改刷新中触底等
    刷新完成自动续拉、整页全重复自动续下一页、页脚
    露出即续拉兜底；页脚可见（触底）时加载动画立即
    显示、固定高不回弹。`UnifiedFeed.swift`

## 改动文件

- `App/Pages/HomePage.swift`（3 设置/6/7）
- `App/Pages/WeiboProvider.swift`、`App/Pages/ZhihuPages.swift`（2/10）
- `App/Shell/ShellTopBar.swift`（4）、`App/Shell/SplashView.swift`（3 新）
- `App/SwifthApp.swift`（3）、Assets SplashIcon.imageset（3 新）
- `App/Unified/UnifiedDetailScaffold.swift`（1/2/8/10）
- `App/Unified/UnifiedFeed.swift`（5/11）
- `App/Unified/UnifiedImage.swift`（8/9）
- `App/Unified/UnifiedModel.swift`、`UnifiedCard.swift`（10）
- `Modules/Weibo/Data/Model/Status.swift`、`WeiboModels.swift`、
  `WeiboLiveCoreService.swift`（10）
- 还原点 `docs/restore-batch27/*.bak`、本台账。
  工作区 diff 含 batch19–26 未提交改动。

## 验证

- 代理转发与 Xcode slim 组件本轮又消失，已恢复
  （proxy-forward 重启、xcode install --slim）。
- 本地 xcodegen + xtool-beta dev build --ipa 成功
  （exit 0），IPA `xtool/Swifth.ipa`
  32,652,298 字节（约 31MB）。
- 真机验证点：详情无底栏/返回恢复、屏蔽再点取消
  四平台、开屏白底雨燕+自定义图、顶栏下缘渐隐、
  状态栏回顶不刷新（手动回顶/双击仍刷）、切回聚合
  一次到位、账号进主页/左滑重登删除、所有图片
  Zoom 进出不浮沉、视频封面不溢出、微博投票卡、
  触底续拉带动画。
- 风险：每格恢复 Zoom 转场源与 batch25 残影嫌疑
  相反取舍（残影根因已修、用户点名 Zoom），真机若
  残影/底栏复发按还原点回退该项；微博投票服务端
  形状未真机样本验证，防御式解析覆盖常见形状，
  若不显示需抓样本字段再补；贴吧/知乎账号主页
  作者流占位待阶段2。

## 下版待办（2026-12-25 琦琦定）
- 顶栏沉浸：去regularMaterial全宽底，safeAreaBar只放控件，scrollEdgeEffectStyle(.soft)，圆按钮glass（Gemini+自查一致，琦琦同意先不开工）
- 圆点指示器放图下方不压图
- 回顶触顶概率误刷新修
- 贴吧进详情图片尺寸缩放变化修
- 聚合不切换：观察链闭包失效+聚合内容像单平台没校准；装轻量诊断日志模块（设置导出，记切换/刷新/加载，默认关），琦琦测试后发诊断
